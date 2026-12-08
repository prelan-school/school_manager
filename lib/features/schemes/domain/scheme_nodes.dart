class SchemeStrandEntity {
  const SchemeStrandEntity({
    required this.id,
    required this.classroomId,
    required this.subjectId,
    required this.code,
    required this.title,
    required this.term,
    required this.createdByTeacherId,
  });

  final String id;
  final String classroomId;
  final String subjectId;
  final String code;
  final String title;
  final String term;
  final String createdByTeacherId;

  SchemeStrandEntity copyWith({
    String? classroomId,
    String? subjectId,
    String? code,
    String? title,
    String? term,
    String? createdByTeacherId,
  }) {
    return SchemeStrandEntity(
      id: id,
      classroomId: classroomId ?? this.classroomId,
      subjectId: subjectId ?? this.subjectId,
      code: code ?? this.code,
      title: title ?? this.title,
      term: term ?? this.term,
      createdByTeacherId: createdByTeacherId ?? this.createdByTeacherId,
    );
  }

  factory SchemeStrandEntity.fromMap(String id, Map<String, dynamic> map) {
    return SchemeStrandEntity(
      id: id,
      classroomId: map['classroomId'] as String? ?? 'cls_5a',
      subjectId: map['subjectId'] as String? ?? '',
      code: map['code'] as String? ?? '',
      title: map['title'] as String? ?? '',
      term: map['term'] as String? ?? 'Term 1',
      createdByTeacherId: map['createdByTeacherId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'classroomId': classroomId,
        'subjectId': subjectId,
        'code': code,
        'title': title,
        'term': term,
        'createdByTeacherId': createdByTeacherId,
      };
}

class SchemeSubstrandEntity {
  const SchemeSubstrandEntity({
    required this.id,
    required this.strandId,
    required this.subjectId,
    required this.code,
    required this.title,
    required this.learningOutcome,
    required this.targetLessons,
    this.weekLabel = '',
    this.indicators = const [],
    this.keyInquiryQuestions = const [],
    this.learningExperiences = '',
    this.learningResources = const [],
    this.assessmentMethods = const [],
    this.suggestedEvidence = '',
    this.coreCompetencies = const [],
    this.coreValues = const [],
    this.pciFocus = const [],
    this.rubrics = const {},
  });

  final String id;
  final String strandId;
  final String subjectId;
  final String code;
  final String title;
  final String learningOutcome;
  final int targetLessons;

  /// Rich CBE / Scheme of Work & Assessment Book alignment fields
  final String weekLabel;
  final List<String> indicators;
  final List<String> keyInquiryQuestions;
  final String learningExperiences;
  final List<String> learningResources;
  final List<String> assessmentMethods;
  final String suggestedEvidence;
  final List<String> coreCompetencies;
  final List<String> coreValues;
  final List<String> pciFocus;

  /// Expected level descriptors keyed by mastery short code: 'EE', 'ME', 'AE', 'BE'
  final Map<String, String> rubrics;

  String? rubricFor(String shortCode) {
    final val = rubrics[shortCode.toUpperCase()]?.trim();
    return (val != null && val.isNotEmpty) ? val : null;
  }

  bool get hasRichCurriculumData =>
      weekLabel.trim().isNotEmpty ||
      indicators.isNotEmpty ||
      keyInquiryQuestions.isNotEmpty ||
      learningExperiences.trim().isNotEmpty ||
      learningResources.isNotEmpty ||
      assessmentMethods.isNotEmpty ||
      suggestedEvidence.trim().isNotEmpty ||
      coreCompetencies.isNotEmpty ||
      coreValues.isNotEmpty ||
      pciFocus.isNotEmpty ||
      rubrics.values.any((v) => v.trim().isNotEmpty);

  SchemeSubstrandEntity copyWith({
    String? strandId,
    String? subjectId,
    String? code,
    String? title,
    String? learningOutcome,
    int? targetLessons,
    String? weekLabel,
    List<String>? indicators,
    List<String>? keyInquiryQuestions,
    String? learningExperiences,
    List<String>? learningResources,
    List<String>? assessmentMethods,
    String? suggestedEvidence,
    List<String>? coreCompetencies,
    List<String>? coreValues,
    List<String>? pciFocus,
    Map<String, String>? rubrics,
  }) {
    return SchemeSubstrandEntity(
      id: id,
      strandId: strandId ?? this.strandId,
      subjectId: subjectId ?? this.subjectId,
      code: code ?? this.code,
      title: title ?? this.title,
      learningOutcome: learningOutcome ?? this.learningOutcome,
      targetLessons: targetLessons ?? this.targetLessons,
      weekLabel: weekLabel ?? this.weekLabel,
      indicators: indicators ?? this.indicators,
      keyInquiryQuestions: keyInquiryQuestions ?? this.keyInquiryQuestions,
      learningExperiences: learningExperiences ?? this.learningExperiences,
      learningResources: learningResources ?? this.learningResources,
      assessmentMethods: assessmentMethods ?? this.assessmentMethods,
      suggestedEvidence: suggestedEvidence ?? this.suggestedEvidence,
      coreCompetencies: coreCompetencies ?? this.coreCompetencies,
      coreValues: coreValues ?? this.coreValues,
      pciFocus: pciFocus ?? this.pciFocus,
      rubrics: rubrics ?? this.rubrics,
    );
  }

  static List<String> _readStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static Map<String, String> _readRubrics(dynamic raw) {
    if (raw is Map) {
      final out = <String, String>{};
      raw.forEach((k, v) {
        final key = k.toString().trim().toUpperCase();
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          out[key] = val;
        }
      });
      return out;
    }
    return const {};
  }

  factory SchemeSubstrandEntity.fromMap(String id, Map<String, dynamic> map) {
    return SchemeSubstrandEntity(
      id: id,
      strandId: map['strandId'] as String? ?? '',
      subjectId: map['subjectId'] as String? ?? '',
      code: map['code'] as String? ?? '',
      title: map['title'] as String? ?? '',
      learningOutcome: map['learningOutcome'] as String? ?? '',
      targetLessons: (map['targetLessons'] as num?)?.toInt() ?? 4,
      weekLabel: map['weekLabel'] as String? ?? '',
      indicators: _readStringList(map['indicators']),
      keyInquiryQuestions: _readStringList(map['keyInquiryQuestions']),
      learningExperiences: map['learningExperiences'] as String? ?? '',
      learningResources: _readStringList(map['learningResources']),
      assessmentMethods: _readStringList(map['assessmentMethods']),
      suggestedEvidence: map['suggestedEvidence'] as String? ?? '',
      coreCompetencies: _readStringList(map['coreCompetencies']),
      coreValues: _readStringList(map['coreValues']),
      pciFocus: _readStringList(map['pciFocus']),
      rubrics: _readRubrics(map['rubrics']),
    );
  }

  Map<String, dynamic> toMap() => {
        'strandId': strandId,
        'subjectId': subjectId,
        'code': code,
        'title': title,
        'learningOutcome': learningOutcome,
        'targetLessons': targetLessons,
        if (weekLabel.isNotEmpty) 'weekLabel': weekLabel,
        if (indicators.isNotEmpty) 'indicators': indicators,
        if (keyInquiryQuestions.isNotEmpty)
          'keyInquiryQuestions': keyInquiryQuestions,
        if (learningExperiences.isNotEmpty)
          'learningExperiences': learningExperiences,
        if (learningResources.isNotEmpty) 'learningResources': learningResources,
        if (assessmentMethods.isNotEmpty) 'assessmentMethods': assessmentMethods,
        if (suggestedEvidence.isNotEmpty) 'suggestedEvidence': suggestedEvidence,
        if (coreCompetencies.isNotEmpty) 'coreCompetencies': coreCompetencies,
        if (coreValues.isNotEmpty) 'coreValues': coreValues,
        if (pciFocus.isNotEmpty) 'pciFocus': pciFocus,
        if (rubrics.isNotEmpty) 'rubrics': rubrics,
      };
}
