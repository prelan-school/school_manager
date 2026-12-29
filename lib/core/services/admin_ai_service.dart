import 'dart:convert';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../ecs/admin_ai_insights.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/snapshot_pseudonymizer.dart';

/// Session cache keyed by academic year so admin navigation across pages keeps
/// the active Gemini briefing without re-calling the API unnecessarily.
final adminAiBriefingCacheProvider =
    StateProvider<Map<String, AdminBriefingReport>>((ref) => const {});

class AdminAiService {
  const AdminAiService._();

  static const String _modelName = 'gemini-3.5-flash-lite';
  static const String _vertexLocation = 'global';
  static bool _appCheckActivated = false;

  static FirebaseAI _vertexBackend() => FirebaseAI.vertexAI(
        appCheck: _appCheckActivated ? FirebaseAppCheck.instance : null,
        auth: FirebaseAuth.instance,
        location: _vertexLocation,
      );

  static void setAppCheckActivated(bool active) {
    _appCheckActivated = active;
  }

  static bool get isAppCheckActivated => _appCheckActivated;

  static GenerativeModel createStructuredModel({
    required String systemInstruction,
    required Schema schema,
    double temperature = 0.25,
  }) {
    if (Firebase.apps.isEmpty) {
      throw StateError(
        'Firebase is not connected (Demo Mode). Sign in with Firebase to generate live Gemini drafts.',
      );
    }
    return _vertexBackend().generativeModel(
      model: _modelName,
      systemInstruction: Content.system(systemInstruction),
      generationConfig: GenerationConfig(
        responseMimeType: 'application/json',
        responseSchema: schema,
        temperature: temperature,
      ),
    );
  }

  static final Schema _briefingSchema = Schema.object(
    description:
        'Prioritized school administration briefing ordered from most urgent to least urgent.',
    properties: {
      'schoolHealthScore': Schema.integer(
        description:
            'Overall school operational and academic health score from 0 to 100.',
      ),
      'prioritySummary': Schema.string(
        description:
            'Single concise headline naming the number-one priority needing immediate admin attention.',
      ),
      'executiveOverview': Schema.string(
        description:
            'Concise 2 to 3 sentence executive summary covering attendance, learner support, curriculum pacing, and pending parent follow-ups.',
      ),
      'urgentAlerts': Schema.array(
        description:
            'Ordered list of school issues sorted strictly descending from highest priorityScore (most attention needed) to lowest.',
        items: Schema.object(
          properties: {
            'title': Schema.string(
              description: 'Short clear issue title under 10 words.',
            ),
            'area': Schema.string(
              description: 'Operational or academic area affected.',
            ),
            'category': Schema.enumString(
              enumValues: ['attendance', 'academics', 'curriculum', 'operations'],
              description: 'Primary category of this insight.',
            ),
            'severity': Schema.enumString(
              enumValues: ['critical', 'high', 'medium', 'low'],
              description: 'Urgency tier matching priorityScore.',
            ),
            'priorityScore': Schema.integer(
              description:
                  'Urgency score from 1 to 100 where 100 needs immediate attention and 1 is informational.',
            ),
            'affectedCount': Schema.integer(
              description:
                  'Count of affected learners, classrooms, plans, or records.',
            ),
            'targetRoute': Schema.enumString(
              enumValues: [
                '/register',
                '/learners',
                '/coverage',
                '/lessons',
                '/diary',
                '/classrooms',
                '/schemes',
                '/assessments',
                '/setup',
              ],
              description: 'Best matching app route for resolving this issue.',
            ),
            'summary': Schema.string(
              description:
                  'Specific data-backed explanation referencing counts, classes, subjects, or aliases.',
            ),
            'recommendedAction': Schema.string(
              description: 'Concrete next step for the administrator.',
            ),
          },
          optionalProperties: [],
        ),
      ),
      'positiveHighlights': Schema.array(
        description:
            '2 to 4 concise positive trends, top cohorts, or upcoming milestones.',
        items: Schema.object(
          properties: {
            'area': Schema.string(description: 'Positive area label.'),
            'metric': Schema.string(
              description: 'Short metric badge such as 94% present or 12 Exceeding.',
            ),
            'comment': Schema.string(
              description: 'Short insight describing the win or milestone.',
            ),
          },
          optionalProperties: [],
        ),
      ),
    },
    optionalProperties: [],
  );

  static Future<AdminBriefingReport> generateAdminBriefing(
    SchoolEcsState state,
  ) async {
    if (Firebase.apps.isEmpty) {
      throw StateError(
        'Firebase is not connected (Demo Mode). Sign in with Firebase to generate live Gemini insights.',
      );
    }

    final snapshot = buildAdminInsightSnapshot(state);
    final baseline = buildDeterministicAdminBriefing(state);

    final pseudo = SnapshotPseudonymizer(
      state.activeLearners.map((l) => l.name),
      staffNames: state.teachers.map((t) => t.name),
    );
    final maskedSnapshot = pseudo.pseudonymize(snapshot);

    final model = _vertexBackend().generativeModel(
      model: _modelName,
      systemInstruction: Content.system(
        'You are an executive school analytics engine for school administrators. '
        'Analyze the JSON school snapshot and return strictly formatted JSON following the response schema. '
        'NEVER use emojis anywhere in your output. '
        'Rank urgentAlerts strictly from MOST urgent (highest priorityScore near 95-100) to LEAST urgent (lowest priorityScore near 10-35). '
        'Prioritize in this weighting order unless metrics dictate otherwise: '
        '1) Learners with multiple early-warning flags (score drops, consecutive low mastery, repeated absences), '
        '2) Classrooms missing today\'s daily attendance register, '
        '3) High recent absences or uniform flags, '
        '4) Overdue un-taught lesson plans blocking delivery, '
        '5) Syllabus sub-strands below 50% coverage, '
        '6) Low-mastery assessment clusters, '
        '7) Pending unsigned parent diary notes. '
        'Keep all text crisp, factual, and grounded exclusively in the numbers and aliases present in the snapshot.',
      ),
      generationConfig: GenerationConfig(
        responseMimeType: 'application/json',
        responseSchema: _briefingSchema,
        temperature: 0.2,
      ),
    );

    final prompt =
        'Analyze this pseudonymized school operational snapshot and produce the prioritized admin briefing JSON:\n${jsonEncode(maskedSnapshot)}';

    final GenerateContentResponse response;
    try {
      response = await model.generateContent([Content.text(prompt)]);
    } catch (err) {
      final msg = err.toString();
      if (msg.contains('App Check') || msg.contains('401')) {
        throw StateError(
          'Firebase App Check verification failed. If running on localhost, open Chrome DevTools Console, copy the printed "App Check debug token" UUID, and add it under Firebase Console -> App Check -> Apps -> Web -> Manage debug tokens.',
        );
      }
      rethrow;
    }
    final rawText = (response.text ?? '').trim();
    if (rawText.isEmpty) {
      throw StateError('Gemini returned an empty briefing response.');
    }

    final decoded = jsonDecode(rawText);
    if (decoded is! Map) {
      throw StateError('Unexpected AI briefing payload format.');
    }

    final restored = Map<String, dynamic>.from(
      pseudo.restore(Map<String, dynamic>.from(decoded)) as Map,
    );

    return parseAndNormalizeBriefingJson(
      restored,
      academicYear: state.activeAcademicYear,
      fromAiApi: true,
      generatedAt: DateTime.now().toIso8601String(),
      fallbackHealthScore: baseline.schoolHealthScore,
    );
  }
}
