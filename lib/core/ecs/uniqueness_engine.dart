import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import 'academic_year.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

/// Canonicalizes a code or admission number for duplicate comparison:
/// strips spaces, hyphens, underscores, slashes, and punctuation while
/// preserving case-insensitive alphanumeric identity.
String canonicalCompactKey(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '');
}

/// Canonicalizes a human-readable label (locations, streams, titles) by
/// collapsing separators and whitespace into single underscores.
String canonicalLabelKey(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}

/// Deterministically encodes an email address into a collision-free
/// Firestore document-safe key (no '/', whitespace, or dot ambiguity).
String canonicalEmailLockKey(String email) {
  final lower = email.trim().toLowerCase();
  if (lower.isEmpty) return '';
  final buf = StringBuffer();
  for (final unit in lower.codeUnits) {
    if ((unit >= 97 && unit <= 122) || (unit >= 48 && unit <= 57)) {
      buf.writeCharCode(unit);
    } else if (unit == 64) {
      buf.write('_at_');
    } else if (unit == 46) {
      buf.write('_dot_');
    } else if (unit == 45) {
      buf.write('_h_');
    } else if (unit == 95) {
      buf.write('_u_');
    } else {
      buf.write('_x${unit.toRadixString(16)}_');
    }
  }
  return buf.toString();
}

String _safeDocPart(String raw) {
  final cleaned = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'none' : cleaned;
}

String _capKeyId(String raw) {
  if (raw.length <= 120) return raw;
  // Deterministic dual 31-bit suffix (exact in both Dart VM and JS/Web)
  // so long titles still produce unique Firestore document IDs <= 128 chars.
  var h1 = 0x1234567;
  var h2 = 0x7654321;
  for (final unit in raw.codeUnits) {
    h1 = ((h1 * 31) + unit) & 0x7FFFFFFF;
    h2 = ((h2 * 131) + unit + 17) & 0x7FFFFFFF;
  }
  final hex =
      '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  return '${raw.substring(0, 100)}_$hex';
}

String _resolveGradeId(
  String? explicitGrade,
  String? classroomId,
  List<ClassroomEntity> classrooms,
) {
  final raw = (explicitGrade ?? '').trim();
  if (raw.isNotEmpty) {
    final gId = canonicalGradeId(raw);
    if (gId != null) return gId;
    return _safeDocPart(raw);
  }
  final clsId = (classroomId ?? '').trim();
  if (clsId.isNotEmpty) {
    final cls = classrooms.where((c) => c.id == clsId).firstOrNull;
    if (cls != null && cls.gradeLevel.trim().isNotEmpty) {
      return canonicalGradeId(cls.gradeLevel) ?? _safeDocPart(cls.gradeLevel);
    }
  }
  return 'grade_unspecified';
}

class UniqueConflict {
  const UniqueConflict({
    required this.keyId,
    required this.entityType,
    required this.conflictingEntityId,
    required this.ownerLabel,
    required this.displayValue,
    required this.message,
    this.isArchived = false,
    this.archivedAt,
    this.isSecondaryWarning = false,
  });

  final String keyId;
  final String entityType;
  final String conflictingEntityId;
  final String ownerLabel;
  final String displayValue;
  final String message;
  final bool isArchived;
  final String? archivedAt;
  final bool isSecondaryWarning;
}

class UniqueKeyLockSpec {
  const UniqueKeyLockSpec({
    required this.keyId,
    required this.entityType,
    required this.entityId,
    required this.scopeKey,
    required this.normalizedValue,
    required this.displayValue,
    required this.ownerLabel,
    this.archived = false,
  });

  final String keyId;
  final String entityType;
  final String entityId;
  final String scopeKey;
  final String normalizedValue;
  final String displayValue;
  final String ownerLabel;
  final bool archived;

  UniqueKeyLockSpec copyWith({bool? archived}) {
    return UniqueKeyLockSpec(
      keyId: keyId,
      entityType: entityType,
      entityId: entityId,
      scopeKey: scopeKey,
      normalizedValue: normalizedValue,
      displayValue: displayValue,
      ownerLabel: ownerLabel,
      archived: archived ?? this.archived,
    );
  }

  Map<String, dynamic> toFirestoreMap({
    required String updatedAt,
    required String updatedBy,
  }) =>
      {
        'entityType': entityType,
        'entityId': entityId,
        'scopeKey': scopeKey,
        'normalizedValue': normalizedValue,
        'displayValue': displayValue,
        'ownerLabel': ownerLabel,
        'archived': archived,
        'updatedAt': updatedAt,
        'updatedBy': updatedBy,
      };
}

class DuplicateRecordException implements Exception {
  DuplicateRecordException(this.conflict);
  final UniqueConflict conflict;

  @override
  String toString() => conflict.message;
}

class IntegrityDuplicateGroup {
  const IntegrityDuplicateGroup({
    required this.keyId,
    required this.entityType,
    required this.displayValue,
    required this.recordLabels,
    required this.includesArchived,
  });

  final String keyId;
  final String entityType;
  final String displayValue;
  final List<String> recordLabels;
  final bool includesArchived;
}

class SchoolIntegrityReport {
  const SchoolIntegrityReport({
    required this.expectedLocks,
    required this.duplicateGroups,
    required this.checkedRecordsCount,
  });

  final List<UniqueKeyLockSpec> expectedLocks;
  final List<IntegrityDuplicateGroup> duplicateGroups;
  final int checkedRecordsCount;

  bool get isClean => duplicateGroups.isEmpty;
}

abstract final class UniquenessRegistry {
  static UniqueKeyLockSpec? learnerAdmSpec(
    LearnerEntity learner, {
    bool archived = false,
    List<ClassroomEntity> classrooms = const [],
  }) {
    final norm = canonicalCompactKey(learner.admissionNo);
    if (norm.isEmpty) return null;
    final clsName = classrooms
        .where((c) => c.id == learner.classroomId)
        .firstOrNull
        ?.name;
    final classSuffix = clsName != null ? ' ($clsName)' : '';
    return UniqueKeyLockSpec(
      keyId: _capKeyId('learner_adm__$norm'),
      entityType: 'learner',
      entityId: learner.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: learner.admissionNo.trim(),
      ownerLabel: '${learner.name.trim()}$classSuffix',
      archived: archived,
    );
  }

  static UniqueKeyLockSpec? subjectCodeSpec(
    SubjectEntity subject, {
    bool archived = false,
  }) {
    final norm = canonicalCompactKey(subject.code);
    if (norm.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('subject_code__$norm'),
      entityType: 'subject',
      entityId: subject.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: subject.code.trim().toUpperCase(),
      ownerLabel: '${subject.code.trim().toUpperCase()}: ${subject.name.trim()}',
      archived: archived,
    );
  }

  static UniqueKeyLockSpec? learningResourceSpec(
    LearningResourceEntity resource,
  ) {
    final norm = canonicalCompactKey(resource.code);
    if (norm.isEmpty) return null;
    final codeDisplay = normalizeCatalogCode(resource.code);
    return UniqueKeyLockSpec(
      keyId: _capKeyId('resource_code__$norm'),
      entityType: 'learning_resource',
      entityId: resource.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: codeDisplay.isEmpty ? resource.code.trim() : codeDisplay,
      ownerLabel: '$codeDisplay: ${resource.name.trim()}',
    );
  }

  static UniqueKeyLockSpec? assessmentMethodSpec(
    AssessmentMethodEntity method,
  ) {
    final norm = canonicalCompactKey(method.code);
    if (norm.isEmpty) return null;
    final codeDisplay = normalizeCatalogCode(method.code);
    return UniqueKeyLockSpec(
      keyId: _capKeyId('method_code__$norm'),
      entityType: 'assessment_method',
      entityId: method.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: codeDisplay.isEmpty ? method.code.trim() : codeDisplay,
      ownerLabel: '$codeDisplay: ${method.name.trim()}',
    );
  }

  static UniqueKeyLockSpec? curriculumTagSpec(CurriculumTagEntity tag) {
    final norm = canonicalCompactKey(tag.code);
    if (norm.isEmpty) return null;
    final codeDisplay = normalizeCatalogCode(tag.code);
    return UniqueKeyLockSpec(
      keyId: _capKeyId('tag_code__$norm'),
      entityType: 'curriculum_tag',
      entityId: tag.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: codeDisplay.isEmpty ? tag.code.trim() : codeDisplay,
      ownerLabel: '$codeDisplay: ${tag.name.trim()}',
    );
  }

  static UniqueKeyLockSpec? rubricDescriptorSpec(
    RubricDescriptorEntity rubric,
  ) {
    final norm = canonicalCompactKey(rubric.code);
    if (norm.isEmpty) return null;
    final codeDisplay = normalizeCatalogCode(rubric.code);
    return UniqueKeyLockSpec(
      keyId: _capKeyId('rubric_code__$norm'),
      entityType: 'rubric_descriptor',
      entityId: rubric.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: codeDisplay.isEmpty ? rubric.code.trim() : codeDisplay,
      ownerLabel: '$codeDisplay (${rubric.level.shortCode}): ${rubric.displayHeading}',
    );
  }

  static UniqueKeyLockSpec? teacherEmailSpec(
    TeacherEntity teacher, {
    bool archived = false,
  }) {
    final email = teacher.email.trim().toLowerCase();
    final key = canonicalEmailLockKey(email);
    if (key.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('teacher_email__$key'),
      entityType: 'teacher',
      entityId: teacher.id,
      scopeKey: 'global',
      normalizedValue: email,
      displayValue: email,
      ownerLabel: '${teacher.name.trim()} ($email)',
      archived: archived,
    );
  }

  static UniqueKeyLockSpec? classroomSpec(
    ClassroomEntity classroom, {
    bool archived = false,
  }) {
    final grade = normalizeGradeLevel(classroom.gradeLevel);
    final gradeId = canonicalGradeId(grade) ?? _safeDocPart(grade);
    final stream = extractStreamName(classroom);
    final streamKey = canonicalLabelKey(
      stream.isNotEmpty ? stream : classroom.name,
    );
    if (gradeId.isEmpty || streamKey.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('classroom__${gradeId}__$streamKey'),
      entityType: 'classroom',
      entityId: classroom.id,
      scopeKey: gradeId,
      normalizedValue: '$gradeId|$streamKey',
      displayValue: classroom.name.trim(),
      ownerLabel: classroom.name.trim(),
      archived: archived,
    );
  }

  static UniqueKeyLockSpec? locationSpec(
    LocationEntity location, {
    bool archived = false,
  }) {
    final key = canonicalLabelKey(location.name);
    if (key.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('location_name__$key'),
      entityType: 'location',
      entityId: location.id,
      scopeKey: 'global',
      normalizedValue: key,
      displayValue: location.name.trim(),
      ownerLabel: '${location.name.trim()} (${location.zone.trim()})',
      archived: archived,
    );
  }

  static UniqueKeyLockSpec? scheduleDaySpec(ScheduleDayEntity day) {
    final norm = canonicalCompactKey(day.code);
    if (norm.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('schedule_day__$norm'),
      entityType: 'schedule_day',
      entityId: day.id,
      scopeKey: 'global',
      normalizedValue: norm,
      displayValue: day.code.trim(),
      ownerLabel: '${day.code.trim()} (${day.label.trim()})',
    );
  }

  static UniqueKeyLockSpec? schemeStrandSpec(
    SchemeStrandEntity strand, {
    List<ClassroomEntity> classrooms = const [],
  }) {
    final yr = normalizeAcademicYear(strand.effectiveAcademicYear);
    final gradeId = _resolveGradeId(
      strand.gradeLevel,
      strand.classroomId,
      classrooms,
    );
    final subjPart = _safeDocPart(strand.subjectId);
    final codeNorm = canonicalCompactKey(strand.code);
    if (codeNorm.isEmpty || subjPart == 'none') return null;
    final resolvedGrade = strand.resolvedGradeLevel(classrooms);
    final gradeLabel = resolvedGrade.isNotEmpty ? resolvedGrade : gradeId;
    return UniqueKeyLockSpec(
      keyId: _capKeyId(
        'strand__${yr}__${gradeId}__${subjPart}__$codeNorm',
      ),
      entityType: 'scheme_strand',
      entityId: strand.id,
      scopeKey: '$yr|$gradeId|$subjPart',
      normalizedValue: codeNorm,
      displayValue: strand.code.trim(),
      ownerLabel:
          '${strand.code.trim()}: ${strand.title.trim()} ($gradeLabel, $yr)',
    );
  }

  static UniqueKeyLockSpec? schemeSubstrandSpec(
    SchemeSubstrandEntity sub, {
    SchemeStrandEntity? parentStrand,
    List<ClassroomEntity> classrooms = const [],
  }) {
    final yr = normalizeAcademicYear(
      sub.academicYear ?? parentStrand?.academicYear ?? '2026',
    );
    final classroomId = parentStrand?.classroomId ?? '';
    final gradeId = _resolveGradeId(
      sub.gradeLevel ?? parentStrand?.gradeLevel,
      classroomId,
      classrooms,
    );
    final subjPart = _safeDocPart(sub.subjectId);
    final codeNorm = canonicalCompactKey(sub.code);
    if (codeNorm.isEmpty || subjPart == 'none') return null;
    final resolvedGrade = (sub.gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(sub.gradeLevel!)
        : (parentStrand?.resolvedGradeLevel(classrooms) ?? '');
    final gradeLabel = resolvedGrade.isNotEmpty
        ? resolvedGrade
        : (parentStrand?.code ?? gradeId);
    return UniqueKeyLockSpec(
      keyId: _capKeyId(
        'substrand__${yr}__${gradeId}__${subjPart}__$codeNorm',
      ),
      entityType: 'scheme_substrand',
      entityId: sub.id,
      scopeKey: '$yr|$gradeId|$subjPart',
      normalizedValue: codeNorm,
      displayValue: sub.code.trim(),
      ownerLabel: '${sub.code.trim()}: ${sub.title.trim()} ($gradeLabel, $yr)',
    );
  }

  static UniqueKeyLockSpec? lessonPlanSpec(
    LessonPlanEntity plan, {
    List<ClassroomEntity> classrooms = const [],
  }) {
    final yr = normalizeAcademicYear(plan.effectiveAcademicYear);
    final gradeId = _resolveGradeId(
      plan.gradeLevel,
      plan.classroomId,
      classrooms,
    );
    final clsPart = _safeDocPart(plan.classroomId);
    final subjPart = _safeDocPart(plan.subjectId);
    final subPart = _safeDocPart(plan.substrandId);
    final datePart = _safeDocPart(plan.scheduledDate);
    final titleKey = canonicalLabelKey(plan.title);
    if (titleKey.isEmpty || datePart == 'none') return null;
    final clsLabel = classrooms
            .where((c) => c.id == plan.classroomId)
            .firstOrNull
            ?.name ??
        plan.classroomId;
    return UniqueKeyLockSpec(
      keyId: _capKeyId(
        'lesson__${yr}__${gradeId}__${clsPart}__${subjPart}__${subPart}__${datePart}__$titleKey',
      ),
      entityType: 'lesson_plan',
      entityId: plan.id,
      scopeKey: '$yr|$gradeId|$clsPart|$subjPart',
      normalizedValue: '$subPart|$datePart|$titleKey',
      displayValue: '${plan.scheduledDate} · ${plan.title.trim()}',
      ownerLabel: '${plan.title.trim()} ($clsLabel on ${plan.scheduledDate})',
    );
  }

  static UniqueKeyLockSpec? dynamicFieldSpec(DynamicFieldDefinition field) {
    final keyPart = canonicalLabelKey(field.key);
    if (keyPart.isEmpty) return null;
    return UniqueKeyLockSpec(
      keyId: _capKeyId('schema__${field.targetEntityType.key}__$keyPart'),
      entityType: 'component_schema',
      entityId: field.id,
      scopeKey: field.targetEntityType.key,
      normalizedValue: keyPart,
      displayValue: field.key.trim(),
      ownerLabel: '${field.label.trim()} (${field.targetEntityType.key})',
      archived: field.archived,
    );
  }

  /// Checks whether [admissionNo] conflicts with any active or archived learner.
  static UniqueConflict? checkLearnerAdm(
    SchoolEcsState state,
    String admissionNo, {
    String? ignoreLearnerId,
  }) {
    final norm = canonicalCompactKey(admissionNo);
    if (norm.isEmpty) return null;

    for (final l in state.learners) {
      if (l.id == ignoreLearnerId) continue;
      if (canonicalCompactKey(l.admissionNo) == norm) {
        final clsName = state.classrooms
                .where((c) => c.id == l.classroomId)
                .firstOrNull
                ?.name ??
            l.classroomId;
        return UniqueConflict(
          keyId: _capKeyId('learner_adm__$norm'),
          entityType: 'learner',
          conflictingEntityId: l.id,
          ownerLabel: '${l.name} ($clsName)',
          displayValue: l.admissionNo,
          message:
              'Admission number "${admissionNo.trim()}" is already registered to ${l.name} in $clsName (${l.admissionNo}).',
        );
      }
    }

    for (final grad in state.graduatedLearners) {
      if (grad.id == ignoreLearnerId) continue;
      final l = grad.learner;
      if (canonicalCompactKey(l.admissionNo) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('learner_adm__$norm'),
          entityType: 'learner',
          conflictingEntityId: grad.id,
          ownerLabel: '${l.name} (${l.admissionNo})',
          displayValue: l.admissionNo,
          isArchived: true,
          archivedAt: grad.exitedAt,
          message:
              'Admission number "${admissionNo.trim()}" belongs to graduated learner ${l.name} (Class of ${grad.exitYear}). Re-enroll from the Graduated directory instead.',
        );
      }
    }

    for (final trans in state.transferredLearners) {
      if (trans.id == ignoreLearnerId) continue;
      final l = trans.learner;
      if (canonicalCompactKey(l.admissionNo) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('learner_adm__$norm'),
          entityType: 'learner',
          conflictingEntityId: trans.id,
          ownerLabel: '${l.name} (${l.admissionNo})',
          displayValue: l.admissionNo,
          isArchived: true,
          archivedAt: trans.exitedAt,
          message:
              'Admission number "${admissionNo.trim()}" belongs to transferred learner ${l.name} (Transferred ${trans.exitYear}). Re-enroll from the Transferred directory instead.',
        );
      }
    }

    for (final arch in state.archivedLearners) {
      if (arch.id == ignoreLearnerId) continue;
      final l = arch.entity;
      if (canonicalCompactKey(l.admissionNo) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('learner_adm__$norm'),
          entityType: 'learner',
          conflictingEntityId: arch.id,
          ownerLabel: '${l.name} (${l.admissionNo})',
          displayValue: l.admissionNo,
          isArchived: true,
          archivedAt: arch.archivedAt,
          message:
              'Admission number "${admissionNo.trim()}" is held by archived learner ${l.name} (archived ${_shortDate(arch.archivedAt)}). Restore the archived learner instead.',
        );
      }
    }
    return null;
  }

  /// Checks whether subject code conflicts (hard block) or subject name matches
  /// an existing subject (secondary warning unless code is unique).
  static UniqueConflict? checkSubject(
    SchoolEcsState state, {
    required String code,
    String name = '',
    String? ignoreSubjectId,
  }) {
    final codeNorm = canonicalCompactKey(code);
    if (codeNorm.isNotEmpty) {
      for (final s in state.subjects) {
        if (s.id == ignoreSubjectId) continue;
        if (canonicalCompactKey(s.code) == codeNorm) {
          return UniqueConflict(
            keyId: _capKeyId('subject_code__$codeNorm'),
            entityType: 'subject',
            conflictingEntityId: s.id,
            ownerLabel: '${s.code}: ${s.name}',
            displayValue: s.code,
            message:
                'Subject code "${code.trim().toUpperCase()}" is already used by "${s.name}" (${s.code}).',
          );
        }
      }
      for (final arch in state.archivedSubjects) {
        if (arch.id == ignoreSubjectId) continue;
        final s = arch.entity;
        if (canonicalCompactKey(s.code) == codeNorm) {
          return UniqueConflict(
            keyId: _capKeyId('subject_code__$codeNorm'),
            entityType: 'subject',
            conflictingEntityId: arch.id,
            ownerLabel: '${s.code}: ${s.name}',
            displayValue: s.code,
            isArchived: true,
            archivedAt: arch.archivedAt,
            message:
                'Subject code "${code.trim().toUpperCase()}" is held by archived subject "${s.name}" (archived ${_shortDate(arch.archivedAt)}). Restore it instead.',
          );
        }
      }
    }

    final nameKey = canonicalLabelKey(name);
    if (nameKey.isNotEmpty) {
      for (final s in state.subjects) {
        if (s.id == ignoreSubjectId) continue;
        if (canonicalLabelKey(s.name) == nameKey) {
          return UniqueConflict(
            keyId: _capKeyId('subject_name__$nameKey'),
            entityType: 'subject',
            conflictingEntityId: s.id,
            ownerLabel: '${s.code}: ${s.name}',
            displayValue: s.name,
            isSecondaryWarning: true,
            message:
                'Subject name "${s.name}" already exists under code ${s.code}. Confirm if creating a distinct track.',
          );
        }
      }
    }
    return null;
  }

  static UniqueConflict? checkLearningResource(
    SchoolEcsState state,
    String code, {
    String? ignoreId,
  }) {
    final norm = canonicalCompactKey(code);
    if (norm.isEmpty) return null;
    for (final r in state.learningResources) {
      if (r.id == ignoreId) continue;
      if (canonicalCompactKey(r.code) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('resource_code__$norm'),
          entityType: 'learning_resource',
          conflictingEntityId: r.id,
          ownerLabel: '${r.code}: ${r.name}',
          displayValue: r.code,
          message:
              'Resource code "${normalizeCatalogCode(code)}" is already assigned to "${r.name}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkAssessmentMethod(
    SchoolEcsState state,
    String code, {
    String? ignoreId,
  }) {
    final norm = canonicalCompactKey(code);
    if (norm.isEmpty) return null;
    for (final m in state.assessmentMethods) {
      if (m.id == ignoreId) continue;
      if (canonicalCompactKey(m.code) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('method_code__$norm'),
          entityType: 'assessment_method',
          conflictingEntityId: m.id,
          ownerLabel: '${m.code}: ${m.name}',
          displayValue: m.code,
          message:
              'Assessment method code "${normalizeCatalogCode(code)}" is already assigned to "${m.name}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkCurriculumTag(
    SchoolEcsState state,
    String code, {
    String? ignoreId,
  }) {
    final norm = canonicalCompactKey(code);
    if (norm.isEmpty) return null;
    for (final t in state.curriculumTags) {
      if (t.id == ignoreId) continue;
      if (canonicalCompactKey(t.code) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('tag_code__$norm'),
          entityType: 'curriculum_tag',
          conflictingEntityId: t.id,
          ownerLabel: '${t.code}: ${t.name}',
          displayValue: t.code,
          message:
              '${t.kind.label} code "${normalizeCatalogCode(code)}" is already assigned to "${t.name}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkRubricDescriptor(
    SchoolEcsState state,
    String code, {
    String? ignoreId,
  }) {
    final norm = canonicalCompactKey(code);
    if (norm.isEmpty) return null;
    for (final r in state.rubricDescriptors) {
      if (r.id == ignoreId) continue;
      if (canonicalCompactKey(r.code) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('rubric_code__$norm'),
          entityType: 'rubric_descriptor',
          conflictingEntityId: r.id,
          ownerLabel: '${r.code}: ${r.displayHeading}',
          displayValue: r.code,
          message:
              'Rubric code "${normalizeCatalogCode(code)}" is already assigned to ${r.level.shortCode} "${r.displayHeading}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkTeacherEmail(
    SchoolEcsState state,
    String email, {
    String? ignoreTeacherId,
  }) {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final key = canonicalEmailLockKey(clean);
    for (final t in state.teachers) {
      if (t.id == ignoreTeacherId) continue;
      if (t.email.trim().toLowerCase() == clean) {
        return UniqueConflict(
          keyId: _capKeyId('teacher_email__$key'),
          entityType: 'teacher',
          conflictingEntityId: t.id,
          ownerLabel: '${t.name} ($clean)',
          displayValue: clean,
          message:
              'Staff email "$clean" is already registered to ${t.name}.',
        );
      }
    }
    for (final arch in state.archivedTeachers) {
      if (arch.id == ignoreTeacherId) continue;
      final t = arch.entity;
      if (t.email.trim().toLowerCase() == clean) {
        return UniqueConflict(
          keyId: _capKeyId('teacher_email__$key'),
          entityType: 'teacher',
          conflictingEntityId: arch.id,
          ownerLabel: '${t.name} ($clean)',
          displayValue: clean,
          isArchived: true,
          archivedAt: arch.archivedAt,
          message:
              'Staff email "$clean" is held by archived teacher ${t.name} (archived ${_shortDate(arch.archivedAt)}). Restore the archived profile instead.',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkClassroom(
    SchoolEcsState state, {
    required String gradeLevel,
    required String streamOrName,
    String? ignoreClassroomId,
  }) {
    final normalizedGrade = normalizeGradeLevel(gradeLevel);
    final gradeId =
        canonicalGradeId(normalizedGrade) ?? _safeDocPart(normalizedGrade);
    final streamKey = canonicalLabelKey(streamOrName);
    if (gradeId.isEmpty || streamKey.isEmpty) return null;

    for (final c in state.classrooms) {
      if (c.id == ignoreClassroomId) continue;
      if (normalizeGradeLevel(c.gradeLevel) != normalizedGrade) continue;
      final existingStream = extractStreamName(c);
      if (canonicalLabelKey(
            existingStream.isNotEmpty ? existingStream : c.name,
          ) ==
          streamKey) {
        return UniqueConflict(
          keyId: _capKeyId('classroom__${gradeId}__$streamKey'),
          entityType: 'classroom',
          conflictingEntityId: c.id,
          ownerLabel: c.name,
          displayValue: c.name,
          message:
              '$normalizedGrade already has stream "${existingStream.isNotEmpty ? existingStream : c.name}".',
        );
      }
    }

    for (final arch in state.archivedClassrooms) {
      if (arch.id == ignoreClassroomId) continue;
      final c = arch.entity;
      if (normalizeGradeLevel(c.gradeLevel) != normalizedGrade) continue;
      final existingStream = extractStreamName(c);
      if (canonicalLabelKey(
            existingStream.isNotEmpty ? existingStream : c.name,
          ) ==
          streamKey) {
        return UniqueConflict(
          keyId: _capKeyId('classroom__${gradeId}__$streamKey'),
          entityType: 'classroom',
          conflictingEntityId: arch.id,
          ownerLabel: c.name,
          displayValue: c.name,
          isArchived: true,
          archivedAt: arch.archivedAt,
          message:
              '$normalizedGrade stream "${c.name}" is in the archive (archived ${_shortDate(arch.archivedAt)}). Restore it instead.',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkLocation(
    SchoolEcsState state,
    String name, {
    String? ignoreLocationId,
  }) {
    final key = canonicalLabelKey(name);
    if (key.isEmpty) return null;

    for (final loc in state.locations) {
      if (loc.id == ignoreLocationId) continue;
      if (canonicalLabelKey(loc.name) == key) {
        return UniqueConflict(
          keyId: _capKeyId('location_name__$key'),
          entityType: 'location',
          conflictingEntityId: loc.id,
          ownerLabel: '${loc.name} (${loc.zone})',
          displayValue: loc.name,
          message:
              'Catchment location "${loc.name}" already exists in ${loc.zone}.',
        );
      }
    }
    for (final arch in state.archivedLocations) {
      if (arch.id == ignoreLocationId) continue;
      final loc = arch.entity;
      if (canonicalLabelKey(loc.name) == key) {
        return UniqueConflict(
          keyId: _capKeyId('location_name__$key'),
          entityType: 'location',
          conflictingEntityId: arch.id,
          ownerLabel: '${loc.name} (${loc.zone})',
          displayValue: loc.name,
          isArchived: true,
          archivedAt: arch.archivedAt,
          message:
              'Location "${loc.name}" is in the archive (archived ${_shortDate(arch.archivedAt)}). Restore it instead.',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkScheduleDay(
    SchoolEcsState state,
    String code, {
    String? ignoreDayId,
  }) {
    final norm = canonicalCompactKey(code);
    if (norm.isEmpty) return null;
    for (final d in state.scheduleDays) {
      if (d.id == ignoreDayId) continue;
      if (canonicalCompactKey(d.code) == norm) {
        return UniqueConflict(
          keyId: _capKeyId('schedule_day__$norm'),
          entityType: 'schedule_day',
          conflictingEntityId: d.id,
          ownerLabel: '${d.code} (${d.label})',
          displayValue: d.code,
          message: 'Schedule day "${d.code}" already exists.',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkSchemeStrand(
    SchoolEcsState state, {
    required String academicYear,
    String classroomId = '',
    required String subjectId,
    required String code,
    String? gradeLevel,
    String? ignoreStrandId,
  }) {
    final normCode = canonicalCompactKey(code);
    if (normCode.isEmpty || subjectId.trim().isEmpty) return null;
    final targetYear = normalizeAcademicYear(academicYear);
    final targetGrade = _resolveGradeId(gradeLevel, classroomId, state.classrooms);
    final gradeDisplay = (gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(gradeLevel!)
        : (state.classrooms
                    .where((c) => c.id == classroomId)
                    .firstOrNull
                    ?.gradeLevel ??
                targetGrade);
    for (final s in state.strandsForYear(targetYear)) {
      if (s.id == ignoreStrandId) continue;
      final sGrade = _resolveGradeId(s.gradeLevel, s.classroomId, state.classrooms);
      if (s.subjectId == subjectId &&
          sGrade == targetGrade &&
          canonicalCompactKey(s.code) == normCode) {
        final subjCode = state.subjects
                .where((sub) => sub.id == subjectId)
                .firstOrNull
                ?.code ??
            subjectId;
        return UniqueConflict(
          keyId: _capKeyId(
            'strand__${targetYear}__${targetGrade}__${_safeDocPart(subjectId)}__$normCode',
          ),
          entityType: 'scheme_strand',
          conflictingEntityId: s.id,
          ownerLabel: '${s.code}: ${s.title}',
          displayValue: s.code,
          message:
              'Strand code "${code.trim()}" already exists in $gradeDisplay · $subjCode ($targetYear) for "${s.title}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkSchemeSubstrand(
    SchoolEcsState state, {
    required String academicYear,
    required String strandId,
    required String subjectId,
    required String code,
    String? gradeLevel,
    String? ignoreSubstrandId,
  }) {
    final normCode = canonicalCompactKey(code);
    if (normCode.isEmpty || subjectId.trim().isEmpty) return null;
    final targetYear = normalizeAcademicYear(academicYear);
    final parentStrand =
        state.strands.where((s) => s.id == strandId).firstOrNull;
    final classroomId = parentStrand?.classroomId ?? '';
    final targetGrade = _resolveGradeId(
      gradeLevel ?? parentStrand?.gradeLevel,
      classroomId,
      state.classrooms,
    );
    final resolvedGradeDisplay =
        (gradeLevel ?? '').trim().isNotEmpty
            ? normalizeGradeLevel(gradeLevel!)
            : (parentStrand?.resolvedGradeLevel(state.classrooms) ?? '');
    final gradeDisplay = resolvedGradeDisplay.isNotEmpty
        ? resolvedGradeDisplay
        : targetGrade;
    final strandById = {for (final st in state.strands) st.id: st};
    for (final sub in state.substrandsForYear(targetYear)) {
      if (sub.id == ignoreSubstrandId) continue;
      final subParent = strandById[sub.strandId];
      final subCls = subParent?.classroomId ?? '';
      final subGrade = _resolveGradeId(
        sub.gradeLevel ?? subParent?.gradeLevel,
        subCls,
        state.classrooms,
      );
      if (sub.subjectId == subjectId &&
          subGrade == targetGrade &&
          canonicalCompactKey(sub.code) == normCode) {
        return UniqueConflict(
          keyId: _capKeyId(
            'substrand__${targetYear}__${targetGrade}__${_safeDocPart(subjectId)}__$normCode',
          ),
          entityType: 'scheme_substrand',
          conflictingEntityId: sub.id,
          ownerLabel: '${sub.code}: ${sub.title}',
          displayValue: sub.code,
          message:
              'Substrand code "${code.trim()}" already exists in $gradeDisplay ($targetYear) as "${sub.title}".',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkLessonPlan(
    SchoolEcsState state,
    LessonPlanEntity candidate, {
    String? ignorePlanId,
  }) {
    final spec = lessonPlanSpec(candidate, classrooms: state.classrooms);
    if (spec == null) return null;
    final yr = normalizeAcademicYear(candidate.effectiveAcademicYear);
    for (final existing in state.lessonPlansForYear(yr)) {
      if (existing.id == ignorePlanId) continue;
      final existingSpec =
          lessonPlanSpec(existing, classrooms: state.classrooms);
      if (existingSpec != null && existingSpec.keyId == spec.keyId) {
        return UniqueConflict(
          keyId: spec.keyId,
          entityType: 'lesson_plan',
          conflictingEntityId: existing.id,
          ownerLabel: spec.ownerLabel,
          displayValue: spec.displayValue,
          message:
              'A lesson plan titled "${candidate.title.trim()}" already exists on ${candidate.scheduledDate} for this class and substrand.',
        );
      }
    }
    return null;
  }

  static UniqueConflict? checkDynamicField(
    SchoolEcsState state, {
    required EntityType targetEntityType,
    required String key,
    String? ignoreFieldId,
  }) {
    final normKey = canonicalLabelKey(key);
    if (normKey.isEmpty) return null;
    for (final field in state.dynamicFields) {
      if (field.id == ignoreFieldId) continue;
      if (field.targetEntityType == targetEntityType &&
          canonicalLabelKey(field.key) == normKey) {
        return UniqueConflict(
          keyId: _capKeyId('schema__${targetEntityType.key}__$normKey'),
          entityType: 'component_schema',
          conflictingEntityId: field.id,
          ownerLabel: field.label,
          displayValue: field.key,
          isArchived: field.archived,
          message: field.archived
              ? 'Field key "${field.key}" exists in archived fields ("${field.label}"). Restore it instead.'
              : 'Field key "${field.key}" already exists on ${targetEntityType.key} ("${field.label}").',
        );
      }
    }
    return null;
  }

  /// Audits the entire loaded workspace and generates expected lock specs +
  /// any legacy duplicate groups for Admin cleanup.
  static SchoolIntegrityReport auditWorkspace(SchoolEcsState state) {
    final specsByKey = <String, List<UniqueKeyLockSpec>>{};
    var checked = 0;

    void collect(UniqueKeyLockSpec? spec) {
      checked++;
      if (spec == null) return;
      specsByKey.putIfAbsent(spec.keyId, () => []).add(spec);
    }

    for (final l in state.learners) {
      collect(
        learnerAdmSpec(
          l,
          archived: l.isExited,
          classrooms: state.classrooms,
        ),
      );
    }
    for (final g in state.graduatedLearners) {
      collect(
        learnerAdmSpec(g.learner, archived: true, classrooms: state.classrooms),
      );
    }
    for (final t in state.transferredLearners) {
      collect(
        learnerAdmSpec(t.learner, archived: true, classrooms: state.classrooms),
      );
    }
    for (final a in state.archivedLearners) {
      collect(
        learnerAdmSpec(a.entity, archived: true, classrooms: state.classrooms),
      );
    }
    for (final s in state.subjects) {
      collect(subjectCodeSpec(s));
    }
    for (final a in state.archivedSubjects) {
      collect(subjectCodeSpec(a.entity, archived: true));
    }
    for (final r in state.learningResources) {
      collect(learningResourceSpec(r));
    }
    for (final m in state.assessmentMethods) {
      collect(assessmentMethodSpec(m));
    }
    for (final t in state.curriculumTags) {
      collect(curriculumTagSpec(t));
    }
    for (final r in state.rubricDescriptors) {
      collect(rubricDescriptorSpec(r));
    }
    for (final t in state.teachers) {
      collect(teacherEmailSpec(t));
    }
    for (final a in state.archivedTeachers) {
      collect(teacherEmailSpec(a.entity, archived: true));
    }
    for (final c in state.classrooms) {
      collect(classroomSpec(c));
    }
    for (final a in state.archivedClassrooms) {
      collect(classroomSpec(a.entity, archived: true));
    }
    for (final loc in state.locations) {
      collect(locationSpec(loc));
    }
    for (final a in state.archivedLocations) {
      collect(locationSpec(a.entity, archived: true));
    }
    for (final d in state.scheduleDays) {
      collect(scheduleDaySpec(d));
    }
    final strandById = {for (final s in state.strands) s.id: s};
    for (final s in state.strands) {
      collect(schemeStrandSpec(s, classrooms: state.classrooms));
    }
    for (final sub in state.substrands) {
      collect(
        schemeSubstrandSpec(
          sub,
          parentStrand: strandById[sub.strandId],
          classrooms: state.classrooms,
        ),
      );
    }
    for (final lp in state.lessonPlans) {
      collect(lessonPlanSpec(lp, classrooms: state.classrooms));
    }
    for (final df in state.dynamicFields) {
      collect(dynamicFieldSpec(df));
    }

    final expected = <UniqueKeyLockSpec>[];
    final duplicates = <IntegrityDuplicateGroup>[];
    specsByKey.forEach((keyId, items) {
      // Keep the first non-archived (or first overall) as canonical lock owner.
      items.sort((a, b) => (a.archived ? 1 : 0).compareTo(b.archived ? 1 : 0));
      expected.add(items.first);
      if (items.length > 1) {
        duplicates.add(
          IntegrityDuplicateGroup(
            keyId: keyId,
            entityType: items.first.entityType,
            displayValue: items.first.displayValue,
            recordLabels: items
                .map(
                  (i) => i.archived
                      ? '${i.ownerLabel} [Archived]'
                      : i.ownerLabel,
                )
                .toList(),
            includesArchived: items.any((i) => i.archived),
          ),
        );
      }
    });

    return SchoolIntegrityReport(
      expectedLocks: expected,
      duplicateGroups: duplicates,
      checkedRecordsCount: checked,
    );
  }

  static String _shortDate(String iso) {
    final trimmed = iso.trim();
    return trimmed.length >= 10 ? trimmed.substring(0, 10) : trimmed;
  }
}
