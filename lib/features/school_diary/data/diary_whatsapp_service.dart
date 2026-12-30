import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import '../../../firebase_options.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/diary_whatsapp_log.dart';

/// Master UI toggle for WhatsApp diary notifications.
/// Set back to `true` after Meta approves the WhatsApp display name
/// and `WHATSAPP_ENABLED=true` is deployed on Cloud Functions.
const bool kDiaryWhatsAppEnabled = false;

class DiaryWhatsAppState {
  const DiaryWhatsAppState({
    this.logsByEntryId = const {},
    this.retryingEntryIds = const {},
    this.loading = false,
    this.error,
  });

  final Map<String, DiaryWhatsAppLog> logsByEntryId;
  final Set<String> retryingEntryIds;
  final bool loading;
  final String? error;

  DiaryWhatsAppState copyWith({
    Map<String, DiaryWhatsAppLog>? logsByEntryId,
    Set<String>? retryingEntryIds,
    bool? loading,
    String? error,
    bool clearError = false,
  }) {
    return DiaryWhatsAppState(
      logsByEntryId: logsByEntryId ?? this.logsByEntryId,
      retryingEntryIds: retryingEntryIds ?? this.retryingEntryIds,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DiaryWhatsAppController extends StateNotifier<DiaryWhatsAppState> {
  DiaryWhatsAppController(this._ref) : super(const DiaryWhatsAppState());

  final Ref _ref;

  static const String _functionsRegion = 'us-central1';

  /// Fetches WhatsApp status logs only for the specified loaded diary entry IDs
  /// so refreshing a single date never downloads historical classroom logs.
  Future<void> loadLogsForEntries({
    required String classroomId,
    required Iterable<String> entryIds,
  }) async {
    if (!kDiaryWhatsAppEnabled) return;
    final cleanClassId = classroomId.trim();
    final uniqueIds = entryIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (cleanClassId.isEmpty) return;
    if (!_ref.read(firebaseReadyProvider)) return;

    if (uniqueIds.isEmpty) {
      final nextLogs = Map<String, DiaryWhatsAppLog>.from(state.logsByEntryId)
        ..removeWhere((_, log) => log.classroomId == cleanClassId);
      if (!mounted) return;
      state = state.copyWith(
        logsByEntryId: nextLogs,
        loading: false,
        clearError: true,
      );
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final db = _ref.read(activeFirestoreProvider);
      final chunks = <List<String>>[];
      for (var i = 0; i < uniqueIds.length; i += 10) {
        final end = (i + 10) < uniqueIds.length ? (i + 10) : uniqueIds.length;
        chunks.add(uniqueIds.sublist(i, end));
      }

      final snaps = await Future.wait([
        for (final chunk in chunks)
          db
              .collection('diary_whatsapp_logs')
              .where(FieldPath.documentId, whereIn: chunk)
              .get(),
      ]);

      final nextLogs = Map<String, DiaryWhatsAppLog>.from(state.logsByEntryId)
        ..removeWhere((_, log) => log.classroomId == cleanClassId);
      for (final snap in snaps) {
        for (final doc in snap.docs) {
          final log = DiaryWhatsAppLog.fromMap(doc.id, doc.data());
          nextLogs[log.entryId] = log;
        }
      }

      if (!mounted) return;
      state = state.copyWith(
        logsByEntryId: nextLogs,
        loading: false,
        clearError: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load WhatsApp delivery logs.',
      );
    }
  }

  Future<DiaryWhatsAppLog> retryDiaryEntry({
    required String entryId,
    required String learnerId,
    required String classroomId,
    required bool isLiveSynced,
  }) async {
    if (!isLiveSynced || !_ref.read(firebaseReadyProvider)) {
      throw StateError(
        'Connect to live Firebase with deployed Cloud Functions to send WhatsApp messages.',
      );
    }
    if (state.retryingEntryIds.contains(entryId)) {
      throw StateError('Retry already in progress for this diary entry.');
    }

    final nextRetrying = Set<String>.from(state.retryingEntryIds)..add(entryId);
    state = state.copyWith(retryingEntryIds: nextRetrying, clearError: true);

    try {
      final auth = _ref.read(activeFirebaseAuthProvider);
      final currentUser = auth.currentUser;
      if (currentUser == null) {
        throw StateError('Please sign in again before retrying WhatsApp.');
      }
      final idToken = await currentUser.getIdToken();
      if (idToken == null || idToken.trim().isEmpty) {
        throw StateError('Could not verify sign-in session.');
      }

      final projectId = auth.app.options.projectId.trim().isNotEmpty
          ? auth.app.options.projectId.trim()
          : DefaultFirebaseOptions.currentPlatform.projectId;

      final uri = Uri.https(
        '$_functionsRegion-$projectId.cloudfunctions.net',
        '/retryDiaryWhatsApp',
      );

      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'entryId': entryId}),
          )
          .timeout(const Duration(seconds: 25));

      Map<String, dynamic> decoded = const {};
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      } catch (_) {
        decoded = const {};
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final msg = (decoded['error'] as String?)?.trim();
        throw StateError(
          (msg != null && msg.isNotEmpty)
              ? msg
              : 'Retry failed (HTTP ${response.statusCode}).',
        );
      }

      final previousAttempts = state.logsByEntryId[entryId]?.attempts ?? 0;
      final updated = DiaryWhatsAppLog.fromRetryResponse(
        entryId: entryId,
        learnerId: learnerId,
        classroomId: classroomId,
        previousAttempts: previousAttempts,
        json: decoded,
      );

      if (mounted) {
        final nextLogs = Map<String, DiaryWhatsAppLog>.from(state.logsByEntryId)
          ..[entryId] = updated;
        state = state.copyWith(logsByEntryId: nextLogs, clearError: true);
      }
      return updated;
    } finally {
      if (mounted) {
        final doneRetrying = Set<String>.from(state.retryingEntryIds)
          ..remove(entryId);
        state = state.copyWith(retryingEntryIds: doneRetrying);
      }
    }
  }

  /// Retries multiple diary WhatsApp notifications with bounded concurrency
  /// so class broadcasts can be retried cleanly without flooding the API.
  Future<
      ({
        int sentCount,
        int skippedCount,
        List<String> failedEntryIds,
        String? firstError,
      })> retryDiaryEntriesBatch({
    required List<({String entryId, String learnerId, String classroomId})>
        items,
    required bool isLiveSynced,
  }) async {
    if (!isLiveSynced || !_ref.read(firebaseReadyProvider)) {
      throw StateError(
        'Connect to live Firebase with deployed Cloud Functions to send WhatsApp messages.',
      );
    }
    var sentCount = 0;
    var skippedCount = 0;
    final failedEntryIds = <String>[];
    String? firstError;

    const batchWidth = 3;
    for (var i = 0; i < items.length; i += batchWidth) {
      final end = (i + batchWidth) > items.length ? items.length : (i + batchWidth);
      final chunk = items.sublist(i, end);
      await Future.wait(
        chunk.map((item) async {
          try {
            final res = await retryDiaryEntry(
              entryId: item.entryId,
              learnerId: item.learnerId,
              classroomId: item.classroomId,
              isLiveSynced: isLiveSynced,
            );
            if (res.status == DiaryWhatsAppStatus.sent) {
              sentCount++;
            } else if (res.status == DiaryWhatsAppStatus.skipped) {
              skippedCount++;
            } else {
              failedEntryIds.add(item.entryId);
              firstError ??= res.errorMessage ?? 'WhatsApp delivery failed.';
            }
          } catch (e) {
            failedEntryIds.add(item.entryId);
            firstError ??= e.toString();
          }
        }),
      );
    }

    return (
      sentCount: sentCount,
      skippedCount: skippedCount,
      failedEntryIds: failedEntryIds,
      firstError: firstError,
    );
  }
}

final diaryWhatsAppControllerProvider =
    StateNotifierProvider<DiaryWhatsAppController, DiaryWhatsAppState>(
  (ref) => DiaryWhatsAppController(ref),
);
