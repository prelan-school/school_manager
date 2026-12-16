enum PortalRole {
  admin('admin', 'Admin Side'),
  teacher('teacher', 'Teacher Side'),
  parent('parent', 'Parent Portal');

  const PortalRole(this.key, this.label);
  final String key;
  final String label;

  static PortalRole fromKey(String? raw) {
    return PortalRole.values.firstWhere(
      (r) => r.key == raw,
      orElse: () => PortalRole.parent,
    );
  }
}

enum EntityType {
  learner('learner'),
  diaryEntry('diary_entry'),
  schemeStrand('scheme_strand'),
  schemeSubstrand('scheme_substrand'),
  assessmentEntry('assessment_entry'),
  lessonPlan('lesson_plan'),
  timetableSlot('timetable_slot'),
  scheduleDay('schedule_day'),
  attendanceRecord('attendance_record'),
  location('location');

  const EntityType(this.key);
  final String key;

  static EntityType fromKey(String raw) {
    return EntityType.values.firstWhere(
      (e) => e.key == raw,
      orElse: () => EntityType.diaryEntry,
    );
  }
}

enum DynamicFieldType {
  text('text'),
  number('number'),
  boolean('boolean'),
  select('select'),
  date('date');

  const DynamicFieldType(this.key);
  final String key;

  static DynamicFieldType fromKey(String? raw) {
    return DynamicFieldType.values.firstWhere(
      (t) => t.key == raw,
      orElse: () => DynamicFieldType.text,
    );
  }
}

class DynamicFieldDefinition {
  const DynamicFieldDefinition({
    required this.id,
    required this.targetEntityType,
    required this.key,
    required this.label,
    required this.fieldType,
    this.options = const [],
    this.required = false,
    required this.visibleTo,
    required this.editableBy,
    required this.description,
    this.archived = false,
  });

  final String id;
  final EntityType targetEntityType;
  final String key;
  final String label;
  final DynamicFieldType fieldType;
  final List<String> options;
  final bool required;
  final List<PortalRole> visibleTo;
  final List<PortalRole> editableBy;
  final String description;
  final bool archived;

  bool isVisibleTo(PortalRole role) => visibleTo.contains(role);
  bool isEditableBy(PortalRole role) => editableBy.contains(role);

  DynamicFieldDefinition copyWith({
    EntityType? targetEntityType,
    String? key,
    String? label,
    DynamicFieldType? fieldType,
    List<String>? options,
    bool? required,
    List<PortalRole>? visibleTo,
    List<PortalRole>? editableBy,
    String? description,
    bool? archived,
  }) {
    return DynamicFieldDefinition(
      id: id,
      targetEntityType: targetEntityType ?? this.targetEntityType,
      key: key ?? this.key,
      label: label ?? this.label,
      fieldType: fieldType ?? this.fieldType,
      options: options ?? this.options,
      required: required ?? this.required,
      visibleTo: visibleTo ?? this.visibleTo,
      editableBy: editableBy ?? this.editableBy,
      description: description ?? this.description,
      archived: archived ?? this.archived,
    );
  }

  factory DynamicFieldDefinition.fromMap(String id, Map<String, dynamic> map) {
    return DynamicFieldDefinition(
      id: id,
      targetEntityType: EntityType.fromKey(map['targetEntityType'] as String? ?? ''),
      key: map['key'] as String? ?? '',
      label: map['label'] as String? ?? '',
      fieldType: DynamicFieldType.fromKey(map['fieldType'] as String?),
      options: List<String>.from(map['options'] as List<dynamic>? ?? const []),
      required: map['required'] as bool? ?? false,
      visibleTo: (map['visibleTo'] as List<dynamic>? ?? const ['admin'])
          .map((e) => PortalRole.fromKey(e as String?))
          .toList(),
      editableBy: (map['editableBy'] as List<dynamic>? ?? const ['admin'])
          .map((e) => PortalRole.fromKey(e as String?))
          .toList(),
      description: map['description'] as String? ?? '',
      archived: map['archived'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
        'targetEntityType': targetEntityType.key,
        'key': key,
        'label': label,
        'fieldType': fieldType.key,
        'options': options,
        'required': required,
        'visibleTo': visibleTo.map((r) => r.key).toList(),
        'editableBy': editableBy.map((r) => r.key).toList(),
        'description': description,
        'archived': archived,
      };
}

enum PageWidgetId {
  learnerOverview('learner_overview'),
  learnerTimeline('learner_timeline'),
  learnerAssessments('learner_assessments'),
  learnerDiary('learner_diary'),
  learnerAttendance('learner_attendance'),
  learnerTimetable('learner_timetable'),
  learnerEnrollment('learner_enrollment');

  const PageWidgetId(this.key);
  final String key;

  static PageWidgetId fromKey(String? raw) {
    return PageWidgetId.values.firstWhere(
      (w) => w.key == raw,
      orElse: () => PageWidgetId.learnerOverview,
    );
  }
}

class PageWidgetDefinition {
  const PageWidgetDefinition({
    required this.id,
    required this.pageId,
    required this.title,
    required this.description,
    required this.allowedRoles,
    required this.order,
    required this.enabled,
  });

  final PageWidgetId id;
  final String pageId;
  final String title;
  final String description;
  final List<PortalRole> allowedRoles;
  final int order;
  final bool enabled;

  PageWidgetDefinition copyWith({
    List<PortalRole>? allowedRoles,
    int? order,
    bool? enabled,
  }) {
    return PageWidgetDefinition(
      id: id,
      pageId: pageId,
      title: title,
      description: description,
      allowedRoles: allowedRoles ?? this.allowedRoles,
      order: order ?? this.order,
      enabled: enabled ?? this.enabled,
    );
  }

  factory PageWidgetDefinition.fromMap(String id, Map<String, dynamic> map) {
    return PageWidgetDefinition(
      id: PageWidgetId.fromKey(id),
      pageId: map['pageId'] as String? ?? 'learner_profile',
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      allowedRoles: (map['allowedRoles'] as List<dynamic>? ?? const ['admin'])
          .map((r) => PortalRole.fromKey(r as String?))
          .toList(),
      order: (map['order'] as num?)?.toInt() ?? 0,
      enabled: map['enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
        'pageId': pageId,
        'title': title,
        'description': description,
        'allowedRoles': allowedRoles.map((r) => r.key).toList(),
        'order': order,
        'enabled': enabled,
      };
}

class SubjectEntity {
  const SubjectEntity({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;

  factory SubjectEntity.fromMap(String id, Map<String, dynamic> map) {
    return SubjectEntity(
      id: id,
      code: map['code'] as String? ?? '',
      name: map['name'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'code': code,
        'name': name,
      };
}

class StaticGradeLevel {
  const StaticGradeLevel({
    required this.id,
    required this.label,
    required this.shortCode,
    required this.band,
    required this.order,
  });

  final String id;
  final String label;
  final String shortCode;
  final String band;
  final int order;
}

const List<StaticGradeLevel> staticGradeLevels = [
  StaticGradeLevel(id: 'creche', label: 'Creche', shortCode: 'CR', band: 'Early Years', order: 0),
  StaticGradeLevel(id: 'pp1', label: 'PP1', shortCode: 'PP1', band: 'Pre-Primary', order: 1),
  StaticGradeLevel(id: 'pp2', label: 'PP2', shortCode: 'PP2', band: 'Pre-Primary', order: 2),
  StaticGradeLevel(id: 'grade_1', label: 'Grade 1', shortCode: 'G1', band: 'Lower Primary', order: 3),
  StaticGradeLevel(id: 'grade_2', label: 'Grade 2', shortCode: 'G2', band: 'Lower Primary', order: 4),
  StaticGradeLevel(id: 'grade_3', label: 'Grade 3', shortCode: 'G3', band: 'Lower Primary', order: 5),
  StaticGradeLevel(id: 'grade_4', label: 'Grade 4', shortCode: 'G4', band: 'Upper Primary', order: 6),
  StaticGradeLevel(id: 'grade_5', label: 'Grade 5', shortCode: 'G5', band: 'Upper Primary', order: 7),
  StaticGradeLevel(id: 'grade_6', label: 'Grade 6', shortCode: 'G6', band: 'Upper Primary', order: 8),
  StaticGradeLevel(id: 'grade_7', label: 'Grade 7', shortCode: 'G7', band: 'Junior School', order: 9),
  StaticGradeLevel(id: 'grade_8', label: 'Grade 8', shortCode: 'G8', band: 'Junior School', order: 10),
  StaticGradeLevel(id: 'grade_9', label: 'Grade 9', shortCode: 'G9', band: 'Junior School', order: 11),
  StaticGradeLevel(id: 'grade_10', label: 'Grade 10', shortCode: 'G10', band: 'Senior School', order: 12),
  StaticGradeLevel(id: 'grade_11', label: 'Grade 11', shortCode: 'G11', band: 'Senior School', order: 13),
  StaticGradeLevel(id: 'grade_12', label: 'Grade 12', shortCode: 'G12', band: 'Senior School', order: 14),
];

String normalizeGradeLevel(String raw) {
  final cleaned = raw
      .trim()
      .toLowerCase()
      .replaceAll('è', 'e')
      .replaceAll(RegExp(r'[_\-—–]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return '';
  if (cleaned == 'creche' ||
      cleaned == 'cr' ||
      cleaned == 'playgroup' ||
      cleaned == 'nursery') {
    return 'Creche';
  }
  final ppMatch =
      RegExp(r'^(?:pp|pre primary)\s*0*(1|2)$').firstMatch(cleaned);
  if (ppMatch != null) {
    return 'PP${ppMatch.group(1)}';
  }
  final match = RegExp(
    r'^(?:grade|g|std|standard|class|cls|year|yr)?\s*0*(1[0-2]|[1-9])$',
  ).firstMatch(cleaned);
  if (match != null) {
    return 'Grade ${match.group(1)}';
  }
  for (final g in staticGradeLevels) {
    final normId = g.id.replaceAll('_', ' ');
    if (g.label.toLowerCase() == cleaned ||
        g.id == cleaned ||
        normId == cleaned ||
        g.shortCode.toLowerCase() == cleaned) {
      return g.label;
    }
  }
  return raw.trim();
}

bool isValidStaticGradeLevel(String raw) {
  final normalized = normalizeGradeLevel(raw);
  return staticGradeLevels.any((g) => g.label == normalized);
}

String? canonicalGradeId(String raw) {
  final normalized = normalizeGradeLevel(raw);
  for (final g in staticGradeLevels) {
    if (g.label == normalized) return g.id;
  }
  return null;
}

({String gradeLabel, String streamHint}) parseClassroomReference(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (gradeLabel: '', streamHint: '');

  final pureGrade = normalizeGradeLevel(trimmed);
  if (staticGradeLevels.any((g) => g.label == pureGrade)) {
    return (gradeLabel: pureGrade, streamHint: '');
  }

  final cleaned = trimmed
      .toLowerCase()
      .replaceAll('è', 'e')
      .replaceAll(RegExp(r'[_\-—–]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final crecheStream =
      RegExp(r'^(?:creche|cr|playgroup|nursery)\s+(.+)$').firstMatch(cleaned);
  if (crecheStream != null) {
    return (gradeLabel: 'Creche', streamHint: crecheStream.group(1)!.trim());
  }

  final ppStream = RegExp(r'^(?:pp|pre primary)\s*0*(1|2)(?:\s+|(?=[a-z]))(.+)$')
      .firstMatch(cleaned);
  if (ppStream != null) {
    return (
      gradeLabel: 'PP${ppStream.group(1)}',
      streamHint: ppStream.group(2)!.trim(),
    );
  }

  final gradeStream = RegExp(
    r'^(?:grade|g|std|standard|class|cls|year|yr)?\s*0*(1[0-2]|[1-9])(?:\s+|(?=[a-z]))(.+)$',
  ).firstMatch(cleaned);
  if (gradeStream != null) {
    return (
      gradeLabel: 'Grade ${gradeStream.group(1)}',
      streamHint: gradeStream.group(2)!.trim(),
    );
  }

  return (gradeLabel: '', streamHint: trimmed);
}

String? tryNormalizeTermLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final cleaned = trimmed
      .toLowerCase()
      .replaceAll(RegExp(r'[_\-—–]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned == '1' ||
      cleaned == '01' ||
      cleaned == 't1' ||
      cleaned == 't 1' ||
      cleaned == 'term 1' ||
      cleaned == 'term1' ||
      cleaned == 'first term' ||
      cleaned == 'term i' ||
      cleaned == 'i') {
    return 'Term 1';
  }
  if (cleaned == '2' ||
      cleaned == '02' ||
      cleaned == 't2' ||
      cleaned == 't 2' ||
      cleaned == 'term 2' ||
      cleaned == 'term2' ||
      cleaned == 'second term' ||
      cleaned == 'term ii' ||
      cleaned == 'ii') {
    return 'Term 2';
  }
  if (cleaned == '3' ||
      cleaned == '03' ||
      cleaned == 't3' ||
      cleaned == 't 3' ||
      cleaned == 'term 3' ||
      cleaned == 'term3' ||
      cleaned == 'third term' ||
      cleaned == 'term iii' ||
      cleaned == 'iii') {
    return 'Term 3';
  }
  return null;
}

String normalizeTermLabel(String raw, {String fallback = 'Term 1'}) {
  final parsed = tryNormalizeTermLabel(raw);
  if (parsed == null) return raw.trim();
  if (parsed.isEmpty) return fallback;
  return parsed;
}

String normalizeWeekLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final cleaned = trimmed
      .toLowerCase()
      .replaceAll(RegExp(r'[_\s]+'), ' ')
      .replaceAll(RegExp(r'\s*[–—-]\s*'), '-')
      .trim();
  final single = RegExp(r'^(?:weeks?|wks?|wk|w)?\s*0*([1-9][0-9]?)$')
      .firstMatch(cleaned);
  if (single != null) {
    return 'Week ${single.group(1)}';
  }
  final range = RegExp(
    r'^(?:weeks?|wks?|wk|w)?\s*0*([1-9][0-9]?)\s*(?:-|to)\s*(?:weeks?|wks?|wk|w)?\s*0*([1-9][0-9]?)$',
  ).firstMatch(cleaned);
  if (range != null) {
    return 'Weeks ${range.group(1)}-${range.group(2)}';
  }
  return trimmed;
}

int getGradeLevelOrder(String gradeLevel) {
  final normalized = normalizeGradeLevel(gradeLevel);
  for (final g in staticGradeLevels) {
    if (g.label == normalized) return g.order;
  }
  return 999;
}

StaticGradeLevel? staticGradeLevelFor(String gradeLevel) {
  final normalized = normalizeGradeLevel(gradeLevel);
  for (final g in staticGradeLevels) {
    if (g.label == normalized) return g;
  }
  return null;
}

StaticGradeLevel? nextStaticGradeLevel(String gradeLevel) {
  final current = staticGradeLevelFor(gradeLevel);
  if (current == null) return null;
  final nextOrder = current.order + 1;
  for (final g in staticGradeLevels) {
    if (g.order == nextOrder) return g;
  }
  return null;
}

StaticGradeLevel? previousStaticGradeLevel(String gradeLevel) {
  final current = staticGradeLevelFor(gradeLevel);
  if (current == null || current.order <= 0) return null;
  final prevOrder = current.order - 1;
  for (final g in staticGradeLevels) {
    if (g.order == prevOrder) return g;
  }
  return null;
}

String formatClassroomStreamName(String gradeLevel, [String? streamName]) {
  final normalizedGrade = normalizeGradeLevel(gradeLevel);
  final base = normalizedGrade.isEmpty ? gradeLevel.trim() : normalizedGrade;
  final cleanStream = (streamName ?? '').trim();
  if (cleanStream.isEmpty) return base;
  return '$base — $cleanStream';
}

String extractStreamName(ClassroomEntity classroom) {
  final explicit = classroom.streamName?.trim();
  if (explicit != null && explicit.isNotEmpty) return explicit;
  final grade = normalizeGradeLevel(classroom.gradeLevel);
  final name = classroom.name.trim();
  if (name.isEmpty) return '';
  final stripped = name
      .replaceFirst(RegExp('^${RegExp.escape(grade)}', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^[\s—–-]+'), '')
      .trim();
  return stripped.isEmpty ? name : stripped;
}

List<ClassroomEntity> sortClassroomsByGrade(List<ClassroomEntity> classrooms) {
  final copy = [...classrooms];
  copy.sort((a, b) {
    final orderDiff =
        getGradeLevelOrder(a.gradeLevel).compareTo(getGradeLevelOrder(b.gradeLevel));
    if (orderDiff != 0) return orderDiff;
    final streamA = extractStreamName(a).toLowerCase();
    final streamB = extractStreamName(b).toLowerCase();
    final streamDiff = streamA.compareTo(streamB);
    if (streamDiff != 0) return streamDiff;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return copy;
}

class ClassroomEntity {
  const ClassroomEntity({
    required this.id,
    required this.name,
    required this.gradeLevel,
    this.streamName,
    this.roomCode = 'B2-04',
    this.classTeacherId,
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String gradeLevel;
  final String? streamName;
  final String roomCode;
  final String? classTeacherId;
  final String? updatedBy;
  final String? updatedAt;

  ClassroomEntity copyWith({
    String? name,
    String? gradeLevel,
    String? streamName,
    String? roomCode,
    String? classTeacherId,
    bool clearClassTeacher = false,
    String? updatedBy,
    String? updatedAt,
  }) {
    return ClassroomEntity(
      id: id,
      name: name ?? this.name,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      streamName: streamName ?? this.streamName,
      roomCode: roomCode ?? this.roomCode,
      classTeacherId:
          clearClassTeacher ? null : (classTeacherId ?? this.classTeacherId),
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory ClassroomEntity.fromMap(String id, Map<String, dynamic> map) {
    return ClassroomEntity(
      id: id,
      name: map['name'] as String? ?? '',
      gradeLevel: map['gradeLevel'] as String? ?? '',
      streamName: map['streamName'] as String?,
      roomCode: map['roomCode'] as String? ?? 'B2-04',
      classTeacherId: map['classTeacherId'] as String?,
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'gradeLevel': gradeLevel,
        'streamName': streamName,
        'roomCode': roomCode,
        'classTeacherId': classTeacherId,
        'updatedBy': updatedBy,
        'updatedAt': updatedAt,
      };
}

class LocationEntity {
  const LocationEntity({
    required this.id,
    required this.name,
    required this.zone,
    this.notes = '',
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String zone;
  final String notes;
  final String? updatedBy;
  final String? updatedAt;

  LocationEntity copyWith({
    String? name,
    String? zone,
    String? notes,
    String? updatedBy,
    String? updatedAt,
  }) {
    return LocationEntity(
      id: id,
      name: name ?? this.name,
      zone: zone ?? this.zone,
      notes: notes ?? this.notes,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory LocationEntity.fromMap(String id, Map<String, dynamic> map) {
    return LocationEntity(
      id: id,
      name: map['name'] as String? ?? '',
      zone: map['zone'] as String? ?? 'General Catchment',
      notes: map['notes'] as String? ?? '',
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'zone': zone,
        'notes': notes,
        'updatedBy': updatedBy,
        'updatedAt': updatedAt,
      };
}

class ScheduleDayEntity {
  const ScheduleDayEntity({
    required this.id,
    required this.code,
    required this.label,
    required this.order,
    required this.classroomIds,
    this.defaultTimeRange = '08:00 - 08:45',
  });

  final String id;
  final String code;
  final String label;
  final int order;
  final List<String> classroomIds;
  final String defaultTimeRange;

  ScheduleDayEntity copyWith({
    String? code,
    String? label,
    int? order,
    List<String>? classroomIds,
    String? defaultTimeRange,
  }) {
    return ScheduleDayEntity(
      id: id,
      code: code ?? this.code,
      label: label ?? this.label,
      order: order ?? this.order,
      classroomIds: classroomIds ?? this.classroomIds,
      defaultTimeRange: defaultTimeRange ?? this.defaultTimeRange,
    );
  }

  factory ScheduleDayEntity.fromMap(String id, Map<String, dynamic> map) {
    return ScheduleDayEntity(
      id: id,
      code: map['code'] as String? ?? id,
      label: map['label'] as String? ?? (map['code'] as String? ?? id),
      order: (map['order'] as num?)?.toInt() ?? 1,
      classroomIds: List<String>.from(
        map['classroomIds'] as List<dynamic>? ?? const [],
      ),
      defaultTimeRange: map['defaultTimeRange'] as String? ?? '08:00 - 08:45',
    );
  }

  Map<String, dynamic> toMap() => {
        'code': code,
        'label': label,
        'order': order,
        'classroomIds': classroomIds,
        'defaultTimeRange': defaultTimeRange,
      };
}

class TeacherEntity {
  const TeacherEntity({
    required this.id,
    required this.name,
    required this.email,
    required this.subjectIds,
  });

  final String id;
  final String name;
  final String email;
  final List<String> subjectIds;
  List<String> get subjectSpecialties => subjectIds;

  factory TeacherEntity.fromMap(String id, Map<String, dynamic> map) {
    return TeacherEntity(
      id: id,
      name: map['name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      subjectIds: List<String>.from(map['subjectIds'] as List<dynamic>? ?? const []),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'subjectIds': subjectIds,
      };
}

String slugifyFieldKey(String label) {
  return label
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}

String normalizeCatalogCode(String raw) {
  return raw
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'\s+'), '-')
      .replaceAll(RegExp(r'[^A-Z0-9_-]'), '');
}

class LearningResourceEntity {
  const LearningResourceEntity({
    required this.id,
    required this.code,
    required this.name,
    this.category = 'General',
    this.description = '',
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String code;
  final String name;
  final String category;
  final String description;
  final String? updatedBy;
  final String? updatedAt;

  LearningResourceEntity copyWith({
    String? code,
    String? name,
    String? category,
    String? description,
    String? updatedBy,
    String? updatedAt,
  }) {
    return LearningResourceEntity(
      id: id,
      code: code ?? this.code,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory LearningResourceEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawCode = map['code'] as String? ?? '';
    return LearningResourceEntity(
      id: id,
      code: rawCode.trim().isNotEmpty ? normalizeCatalogCode(rawCode) : id.toUpperCase(),
      name: map['name'] as String? ?? '',
      category: map['category'] as String? ?? 'General',
      description: map['description'] as String? ?? '',
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'code': normalizeCatalogCode(code),
        'name': name.trim(),
        'category': category.trim().isEmpty ? 'General' : category.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

class AssessmentMethodEntity {
  const AssessmentMethodEntity({
    required this.id,
    required this.code,
    required this.name,
    this.description = '',
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String code;
  final String name;
  final String description;
  final String? updatedBy;
  final String? updatedAt;

  AssessmentMethodEntity copyWith({
    String? code,
    String? name,
    String? description,
    String? updatedBy,
    String? updatedAt,
  }) {
    return AssessmentMethodEntity(
      id: id,
      code: code ?? this.code,
      name: name ?? this.name,
      description: description ?? this.description,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory AssessmentMethodEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawCode = map['code'] as String? ?? '';
    return AssessmentMethodEntity(
      id: id,
      code: rawCode.trim().isNotEmpty ? normalizeCatalogCode(rawCode) : id.toUpperCase(),
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'code': normalizeCatalogCode(code),
        'name': name.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}


/// The three CBE curriculum tag families that share one reusable catalog.
enum CurriculumTagKind {
  competency('competency', 'Core Competency', 'Core Competencies', 'CC'),
  coreValue('value', 'Core Value', 'Core Values', 'CV'),
  pci('pci', 'PCI', 'PCIs', 'PCI');

  const CurriculumTagKind(
    this.key,
    this.label,
    this.pluralLabel,
    this.codePrefix,
  );

  final String key;
  final String label;
  final String pluralLabel;
  final String codePrefix;

  static CurriculumTagKind fromKey(String? raw) {
    return CurriculumTagKind.values.firstWhere(
      (k) => k.key == raw,
      orElse: () => CurriculumTagKind.competency,
    );
  }
}

/// A reusable Core Competency, Core Value or Pertinent & Contemporary Issue.
/// Schemes and diary entries reference these by [code] so a rename is made
/// once here and shows everywhere.
class CurriculumTagEntity {
  const CurriculumTagEntity({
    required this.id,
    required this.kind,
    required this.code,
    required this.name,
    this.description = '',
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final CurriculumTagKind kind;
  final String code;
  final String name;
  final String description;
  final String? updatedBy;
  final String? updatedAt;

  CurriculumTagEntity copyWith({
    String? code,
    String? name,
    String? description,
    String? updatedBy,
    String? updatedAt,
  }) {
    return CurriculumTagEntity(
      id: id,
      kind: kind,
      code: code ?? this.code,
      name: name ?? this.name,
      description: description ?? this.description,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory CurriculumTagEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawCode = map['code'] as String? ?? '';
    return CurriculumTagEntity(
      id: id,
      kind: CurriculumTagKind.fromKey(map['kind'] as String?),
      code: rawCode.trim().isNotEmpty
          ? normalizeCatalogCode(rawCode)
          : id.toUpperCase(),
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'kind': kind.key,
        'code': normalizeCatalogCode(code),
        'name': name.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

enum RubricLevel {
  ee('EE', 'Exceeding Expectations', 'RUB-EE'),
  me('ME', 'Meeting Expectations', 'RUB-ME'),
  ae('AE', 'Approaching Expectations', 'RUB-AE'),
  be('BE', 'Below Expectations', 'RUB-BE');

  const RubricLevel(this.shortCode, this.label, this.codePrefix);

  final String shortCode;
  final String label;
  final String codePrefix;

  static RubricLevel fromKey(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    return RubricLevel.values.firstWhere(
      (l) => l.shortCode == upper,
      orElse: () => RubricLevel.ee,
    );
  }
}

/// Reusable mastery rubric descriptor for Schemes of Work and Assessment Books.
/// Substrands store [code] inside their `rubrics` map so shared phrasing is
/// authored once and updated everywhere from this catalog.
class RubricDescriptorEntity {
  const RubricDescriptorEntity({
    required this.id,
    required this.level,
    required this.code,
    required this.description,
    this.title = '',
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final RubricLevel level;
  final String code;
  final String title;
  final String description;
  final String? updatedBy;
  final String? updatedAt;

  String get displayHeading =>
      title.trim().isNotEmpty ? title.trim() : description.trim();

  RubricDescriptorEntity copyWith({
    String? code,
    String? title,
    String? description,
    String? updatedBy,
    String? updatedAt,
  }) {
    return RubricDescriptorEntity(
      id: id,
      level: level,
      code: code ?? this.code,
      title: title ?? this.title,
      description: description ?? this.description,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory RubricDescriptorEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawCode = map['code'] as String? ?? '';
    return RubricDescriptorEntity(
      id: id,
      level: RubricLevel.fromKey(map['level'] as String?),
      code: rawCode.trim().isNotEmpty
          ? normalizeCatalogCode(rawCode)
          : id.toUpperCase(),
      title: (map['title'] as String? ?? '').trim(),
      description: (map['description'] as String? ?? '').trim(),
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'level': level.shortCode,
        'code': normalizeCatalogCode(code),
        if (title.trim().isNotEmpty) 'title': title.trim(),
        'description': description.trim(),
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

const List<LearningResourceEntity> defaultLearningResources = [
  LearningResourceEntity(
    id: 'lr_txt',
    code: 'LR-TXT',
    name: 'Course Textbook',
    category: 'Print & Text',
    description: 'Approved learner coursebook and reference chapters.',
  ),
  LearningResourceEntity(
    id: 'lr_wkb',
    code: 'LR-WKB',
    name: 'Squared / Exercise Workbook',
    category: 'Print & Text',
    description: 'Practice exercise book for worked class problems.',
  ),
  LearningResourceEntity(
    id: 'lr_frc',
    code: 'LR-FRC',
    name: 'Fraction Wall Chart',
    category: 'Visual Chart',
    description: 'Classroom wall chart comparing equivalent fraction bars.',
  ),
  LearningResourceEntity(
    id: 'lr_pvg',
    code: 'LR-PVG',
    name: 'Place Value Grid',
    category: 'Visual Chart',
    description: 'Reusable decimal and whole-number place value chart.',
  ),
  LearningResourceEntity(
    id: 'lr_man',
    code: 'LR-MAN',
    name: 'Concrete Manipulatives',
    category: 'Hands-On Kit',
    description: 'Counters, fraction strips, blocks, and measuring tools.',
  ),
  LearningResourceEntity(
    id: 'lr_crd',
    code: 'LR-CRD',
    name: 'Activity & Flash Cards',
    category: 'Print & Cards',
    description: 'Group prompt cards, excerpt slips, and ratio strip cards.',
  ),
  LearningResourceEntity(
    id: 'lr_rto',
    code: 'LR-RTO',
    name: 'Worked Example Chart',
    category: 'Visual Chart',
    description: 'Step-by-step display chart for classroom modeling.',
  ),
  LearningResourceEntity(
    id: 'lr_lab',
    code: 'LR-LAB',
    name: 'Science Lab Apparatus Kit',
    category: 'Lab Equipment',
    description: 'Beakers, droppers, trays, and safe lab observation hardware.',
  ),
  LearningResourceEntity(
    id: 'lr_chm',
    code: 'LR-CHM',
    name: 'Iodine & Leaf Specimen Kit',
    category: 'Lab Equipment',
    description: 'Botanical specimens and starch test indicator reagents.',
  ),
  LearningResourceEntity(
    id: 'lr_dgt',
    code: 'LR-DGT',
    name: 'Digital / Audio-Visual Media',
    category: 'Digital / AV',
    description: 'Projector slides, simulations, and guided audio clips.',
  ),
];

const List<AssessmentMethodEntity> defaultAssessmentMethods = [
  AssessmentMethodEntity(
    id: 'am_obs',
    code: 'OBS',
    name: 'Observation',
    description: 'Direct teacher observation during guided classroom tasks.',
  ),
  AssessmentMethodEntity(
    id: 'am_orl',
    code: 'ORL',
    name: 'Oral Questioning',
    description: 'Targeted verbal checks for conceptual understanding.',
  ),
  AssessmentMethodEntity(
    id: 'am_wrt',
    code: 'WRT',
    name: 'Written Exercise',
    description: 'Classwork problems, short answers, or exit tickets.',
  ),
  AssessmentMethodEntity(
    id: 'am_prj',
    code: 'PRJ',
    name: 'Project / Practical Task',
    description: 'Hands-on investigation, lab practical, or model prototype.',
  ),
  AssessmentMethodEntity(
    id: 'am_prt',
    code: 'PRT',
    name: 'Portfolio Evidence',
    description: 'Curated learner artifacts demonstrating mastery over time.',
  ),
  AssessmentMethodEntity(
    id: 'am_chk',
    code: 'CHK',
    name: 'Observation Checklist',
    description: 'Structured step-by-step criteria checklist per learner.',
  ),
  AssessmentMethodEntity(
    id: 'am_per',
    code: 'PER',
    name: 'Peer / Self Review',
    description: 'Structured peer feedback or self-evaluation reflection.',
  ),
  AssessmentMethodEntity(
    id: 'am_rub',
    code: 'RUB',
    name: 'Rubric Rating',
    description: 'Criterion-referenced EE/ME/AE/BE mastery rubric scoring.',
  ),
];


/// Built-in KICD / BECF tags. They are always present in the catalog; a school
/// can edit their wording (the code stays fixed) and add its own tags.
const List<CurriculumTagEntity> defaultCurriculumTags = [
  // 7 Core Competencies
  CurriculumTagEntity(id: 'cc_com', kind: CurriculumTagKind.competency, code: 'CC-COM', name: 'Communication & Collaboration'),
  CurriculumTagEntity(id: 'cc_ctp', kind: CurriculumTagKind.competency, code: 'CC-CTP', name: 'Critical Thinking & Problem Solving'),
  CurriculumTagEntity(id: 'cc_imc', kind: CurriculumTagKind.competency, code: 'CC-IMC', name: 'Imagination & Creativity'),
  CurriculumTagEntity(id: 'cc_cit', kind: CurriculumTagKind.competency, code: 'CC-CIT', name: 'Citizenship'),
  CurriculumTagEntity(id: 'cc_dig', kind: CurriculumTagKind.competency, code: 'CC-DIG', name: 'Digital Literacy'),
  CurriculumTagEntity(id: 'cc_l2l', kind: CurriculumTagKind.competency, code: 'CC-L2L', name: 'Learning to Learn'),
  CurriculumTagEntity(id: 'cc_sef', kind: CurriculumTagKind.competency, code: 'CC-SEF', name: 'Self-Efficacy'),
  // 11 Core Values
  CurriculumTagEntity(id: 'cv_lov', kind: CurriculumTagKind.coreValue, code: 'CV-LOV', name: 'Love'),
  CurriculumTagEntity(id: 'cv_rsp', kind: CurriculumTagKind.coreValue, code: 'CV-RSP', name: 'Responsibility'),
  CurriculumTagEntity(id: 'cv_res', kind: CurriculumTagKind.coreValue, code: 'CV-RES', name: 'Respect'),
  CurriculumTagEntity(id: 'cv_uni', kind: CurriculumTagKind.coreValue, code: 'CV-UNI', name: 'Unity'),
  CurriculumTagEntity(id: 'cv_pea', kind: CurriculumTagKind.coreValue, code: 'CV-PEA', name: 'Peace'),
  CurriculumTagEntity(id: 'cv_pat', kind: CurriculumTagKind.coreValue, code: 'CV-PAT', name: 'Patriotism'),
  CurriculumTagEntity(id: 'cv_sju', kind: CurriculumTagKind.coreValue, code: 'CV-SJU', name: 'Social Justice'),
  CurriculumTagEntity(id: 'cv_int', kind: CurriculumTagKind.coreValue, code: 'CV-INT', name: 'Integrity'),
  CurriculumTagEntity(id: 'cv_car', kind: CurriculumTagKind.coreValue, code: 'CV-CAR', name: 'Care'),
  CurriculumTagEntity(id: 'cv_exc', kind: CurriculumTagKind.coreValue, code: 'CV-EXC', name: 'Excellence'),
  CurriculumTagEntity(id: 'cv_dgn', kind: CurriculumTagKind.coreValue, code: 'CV-DGN', name: 'Dignity'),
  // Pertinent & Contemporary Issues
  CurriculumTagEntity(id: 'pci_env', kind: CurriculumTagKind.pci, code: 'PCI-ENV', name: 'Environmental Conservation'),
  CurriculumTagEntity(id: 'pci_hhn', kind: CurriculumTagKind.pci, code: 'PCI-HHN', name: 'Health, Hygiene & Nutrition'),
  CurriculumTagEntity(id: 'pci_fin', kind: CurriculumTagKind.pci, code: 'PCI-FIN', name: 'Financial Literacy'),
  CurriculumTagEntity(id: 'pci_lsv', kind: CurriculumTagKind.pci, code: 'PCI-LSV', name: 'Life Skills & Values Education'),
  CurriculumTagEntity(id: 'pci_sdr', kind: CurriculumTagKind.pci, code: 'PCI-SDR', name: 'Safety & Disaster Risk Reduction'),
  CurriculumTagEntity(id: 'pci_dgc', kind: CurriculumTagKind.pci, code: 'PCI-DGC', name: 'Digital Citizenship'),
  CurriculumTagEntity(id: 'pci_csr', kind: CurriculumTagKind.pci, code: 'PCI-CSR', name: 'Civic & Social Responsibility'),
];

/// Built-in reusable CBE rubric descriptors across EE, ME, AE, and BE.
/// Built-ins can have their wording refined while keeping fixed codes, and
/// schools can register their own subject or strand rubric codes.
const List<RubricDescriptorEntity> defaultRubricDescriptors = [
  RubricDescriptorEntity(
    id: 'rub_ee_gen',
    level: RubricLevel.ee,
    code: 'RUB-EE-GEN',
    title: 'Independent Task Mastery',
    description:
        'Completes complex tasks accurately and independently, justifying steps and transferring concepts to new problems.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ee_num',
    level: RubricLevel.ee,
    code: 'RUB-EE-NUM',
    title: 'Multi-Step Mathematical Reasoning',
    description:
        'Solves multi-step problems fluently across representations and explains reasoning accurately without support.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ee_lit',
    level: RubricLevel.ee,
    code: 'RUB-EE-LIT',
    title: 'Fluent & Persuasive Communication',
    description:
        'Produces well-structured work with rich vocabulary, accurate conventions, and strong textual or cited evidence.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ee_prj',
    level: RubricLevel.ee,
    code: 'RUB-EE-PRJ',
    title: 'Safe Inquiry & Design Excellence',
    description:
        'Plans and executes practical investigations safely, records precise observations, and draws insightful conclusions.',
  ),
  RubricDescriptorEntity(
    id: 'rub_me_gen',
    level: RubricLevel.me,
    code: 'RUB-ME-GEN',
    title: 'Consistent Outcome Mastery',
    description:
        'Demonstrates target learning outcomes accurately and consistently with minimal teacher guidance.',
  ),
  RubricDescriptorEntity(
    id: 'rub_me_num',
    level: RubricLevel.me,
    code: 'RUB-ME-NUM',
    title: 'Accurate Standard Calculation',
    description:
        'Applies taught procedures and visual models accurately to solve standard curriculum problems.',
  ),
  RubricDescriptorEntity(
    id: 'rub_me_lit',
    level: RubricLevel.me,
    code: 'RUB-ME-LIT',
    title: 'Clear Structured Expression',
    description:
        'Communicates core ideas clearly using expected structure, relevant details, and mostly accurate conventions.',
  ),
  RubricDescriptorEntity(
    id: 'rub_me_prj',
    level: RubricLevel.me,
    code: 'RUB-ME-PRJ',
    title: 'Reliable Practical Execution',
    description:
        'Follows apparatus and safety instructions properly to complete practical tasks and record accurate observations.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ae_gen',
    level: RubricLevel.ae,
    code: 'RUB-AE-GEN',
    title: 'Developing with Occasional Prompts',
    description:
        'Demonstrates partial mastery of core steps and requires occasional teacher or peer prompts to complete tasks.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ae_num',
    level: RubricLevel.ae,
    code: 'RUB-AE-NUM',
    title: 'Guided Basic Computation',
    description:
        'Completes routine single-step items correctly but needs guided prompts on multi-step or unfamiliar variations.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ae_lit',
    level: RubricLevel.ae,
    code: 'RUB-AE-LIT',
    title: 'Emerging Structure & Mechanics',
    description:
        'Includes main ideas with minor gaps in organization, supporting detail, or language conventions.',
  ),
  RubricDescriptorEntity(
    id: 'rub_ae_prj',
    level: RubricLevel.ae,
    code: 'RUB-AE-PRJ',
    title: 'Guided Practical Participation',
    description:
        'Participates in setting up materials with partner support and names basic observations when prompted.',
  ),
  RubricDescriptorEntity(
    id: 'rub_be_gen',
    level: RubricLevel.be,
    code: 'RUB-BE-GEN',
    title: 'Intensive Guided Support',
    description:
        'Requires step-by-step teacher modeling and concrete support to initiate or complete foundational tasks.',
  ),
  RubricDescriptorEntity(
    id: 'rub_be_num',
    level: RubricLevel.be,
    code: 'RUB-BE-NUM',
    title: 'Concrete Step-by-Step Modeling',
    description:
        'Needs concrete manipulatives and direct step-by-step teacher guidance to identify quantities or perform basic operations.',
  ),
  RubricDescriptorEntity(
    id: 'rub_be_lit',
    level: RubricLevel.be,
    code: 'RUB-BE-LIT',
    title: 'Scaffolded Frame Assistance',
    description:
        'Requires structured writing frames and direct modeling to organize sentences or identify simple ideas.',
  ),
  RubricDescriptorEntity(
    id: 'rub_be_prj',
    level: RubricLevel.be,
    code: 'RUB-BE-PRJ',
    title: 'Direct Hands-On Supervision',
    description:
        'Requires close teacher supervision and step-by-step demonstration to handle tools safely and record simple findings.',
  ),
];

const List<String> _standardWeekOptions = [
  'Week 1',
  'Week 2',
  'Week 3',
  'Week 4',
  'Week 5',
  'Week 6',
  'Week 7',
  'Week 8',
  'Week 9',
  'Week 10',
  'Week 11',
  'Week 12',
  'Week 13',
  'Week 14',
  'Weeks 1-2',
  'Weeks 3-4',
  'Weeks 5-6',
  'Weeks 7-8',
  'Weeks 9-10',
  'Weeks 11-12',
  'Weeks 13-14',
];

List<String> buildPredictableWeekOptions([String? currentValue]) {
  final normalized =
      (currentValue == null || currentValue.trim().isEmpty)
          ? ''
          : normalizeWeekLabel(currentValue);
  if (normalized.isEmpty || _standardWeekOptions.contains(normalized)) {
    return _standardWeekOptions;
  }
  return [normalized, ..._standardWeekOptions];
}

const List<int> _standardLessonCounts = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15];

List<int> buildPredictableLessonCountOptions([int? currentValue]) {
  if (currentValue == null ||
      currentValue <= 0 ||
      _standardLessonCounts.contains(currentValue)) {
    return _standardLessonCounts;
  }
  return [..._standardLessonCounts, currentValue]..sort();
}

String _catalogLookupKey(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

LearningResourceEntity? findLearningResourceByToken(
  List<LearningResourceEntity> catalog,
  String token,
) {
  final clean = token.trim();
  if (clean.isEmpty) return null;
  final lower = clean.toLowerCase();
  final compact = _catalogLookupKey(clean);
  for (final item in catalog) {
    if (item.id.toLowerCase() == lower ||
        item.code.toLowerCase() == lower ||
        item.name.toLowerCase() == lower ||
        _catalogLookupKey(item.code) == compact ||
        _catalogLookupKey(item.name) == compact) {
      return item;
    }
  }
  return null;
}

AssessmentMethodEntity? findAssessmentMethodByToken(
  List<AssessmentMethodEntity> catalog,
  String token,
) {
  final clean = token.trim();
  if (clean.isEmpty) return null;
  final lower = clean.toLowerCase();
  final compact = _catalogLookupKey(clean);
  for (final item in catalog) {
    if (item.id.toLowerCase() == lower ||
        item.code.toLowerCase() == lower ||
        item.name.toLowerCase() == lower ||
        _catalogLookupKey(item.code) == compact ||
        _catalogLookupKey(item.name) == compact) {
      return item;
    }
  }
  const friendlyAliasToCode = {
    'peerreview': 'PER',
    'selfreview': 'PER',
    'practical': 'PRJ',
    'practicaltask': 'PRJ',
    'project': 'PRJ',
    'checklist': 'CHK',
    'portfolio': 'PRT',
    'rubric': 'RUB',
    'oral': 'ORL',
    'written': 'WRT',
    'observations': 'OBS',
  };
  final aliasCode = friendlyAliasToCode[compact];
  if (aliasCode != null) {
    for (final item in catalog) {
      if (item.code.toUpperCase() == aliasCode) return item;
    }
  }
  return null;
}

({List<String> canonical, List<String> unmatched})
    canonicalizeLearningResourceTokens(
  List<LearningResourceEntity> catalog,
  Iterable<String> tokens,
) {
  final effectiveCatalog =
      catalog.isNotEmpty ? catalog : defaultLearningResources;
  final out = <String>[];
  final seen = <String>{};
  final unmatched = <String>[];
  for (final raw in tokens) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final match = findLearningResourceByToken(effectiveCatalog, trimmed);
    final value = match != null ? match.code : trimmed;
    final key = value.toLowerCase();
    if (seen.add(key)) {
      out.add(value);
    }
    if (match == null) {
      unmatched.add(trimmed);
    }
  }
  return (canonical: out, unmatched: unmatched);
}

({List<String> canonical, List<String> unmatched})
    canonicalizeAssessmentMethodTokens(
  List<AssessmentMethodEntity> catalog,
  Iterable<String> tokens,
) {
  final effectiveCatalog =
      catalog.isNotEmpty ? catalog : defaultAssessmentMethods;
  final out = <String>[];
  final seen = <String>{};
  final unmatched = <String>[];
  for (final raw in tokens) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final match = findAssessmentMethodByToken(effectiveCatalog, trimmed);
    final value = match != null ? match.code : trimmed;
    final key = value.toLowerCase();
    if (seen.add(key)) {
      out.add(value);
    }
    if (match == null) {
      unmatched.add(trimmed);
    }
  }
  return (canonical: out, unmatched: unmatched);
}

String formatLearningResourceLabel(
  String token,
  List<LearningResourceEntity> catalog,
) {
  final effectiveCatalog =
      catalog.isNotEmpty ? catalog : defaultLearningResources;
  final match = findLearningResourceByToken(effectiveCatalog, token);
  if (match == null) return token.trim();
  return '${match.code} · ${match.name}';
}

String formatAssessmentMethodLabel(
  String token,
  List<AssessmentMethodEntity> catalog,
) {
  final effectiveCatalog =
      catalog.isNotEmpty ? catalog : defaultAssessmentMethods;
  final match = findAssessmentMethodByToken(effectiveCatalog, token);
  if (match == null) return token.trim();
  return '${match.code} · ${match.name}';
}

String formatAssessmentMethodName(
  String token,
  List<AssessmentMethodEntity> catalog,
) {
  final effectiveCatalog =
      catalog.isNotEmpty ? catalog : defaultAssessmentMethods;
  final match = findAssessmentMethodByToken(effectiveCatalog, token);
  if (match == null) return token.trim();
  return '${match.name} (${match.code})';
}

List<String> resolveLearningResourceDisplays(
  List<String> tokens,
  List<LearningResourceEntity> catalog,
) =>
    tokens
        .map((t) => formatLearningResourceLabel(t, catalog))
        .where((s) => s.isNotEmpty)
        .toList();

List<String> resolveAssessmentMethodDisplays(
  List<String> tokens,
  List<AssessmentMethodEntity> catalog,
) =>
    tokens
        .map((t) => formatAssessmentMethodLabel(t, catalog))
        .where((s) => s.isNotEmpty)
        .toList();


// ---------------------------------------------------------------------------
// Curriculum tag catalog helpers (Core Competencies, Core Values, PCIs)
// ---------------------------------------------------------------------------

int compareCurriculumTags(CurriculumTagEntity a, CurriculumTagEntity b) {
  final byKind = a.kind.index.compareTo(b.kind.index);
  return byKind != 0 ? byKind : a.code.compareTo(b.code);
}

bool isBuiltInCurriculumTagId(String id) =>
    defaultCurriculumTags.any((d) => d.id == id);

/// Built-in tags are always present; stored documents with the same id replace
/// the built-in wording, and any extra documents are the school's own tags.
List<CurriculumTagEntity> mergeCurriculumTagsWithDefaults(
  Iterable<CurriculumTagEntity> stored,
) {
  final byId = <String, CurriculumTagEntity>{
    for (final d in defaultCurriculumTags) d.id: d,
  };
  for (final s in stored) {
    byId[s.id] = s;
  }
  return byId.values.toList()..sort(compareCurriculumTags);
}

List<CurriculumTagEntity> curriculumTagsOfKind(
  Iterable<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
) =>
    [
      for (final t in catalog)
        if (t.kind == kind) t,
    ];

List<CurriculumTagEntity> effectiveCurriculumTags(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
) {
  final live = curriculumTagsOfKind(catalog, kind);
  return live.isNotEmpty
      ? live
      : curriculumTagsOfKind(defaultCurriculumTags, kind);
}

/// Wording people commonly type that should still land on the right code.
const Map<String, String> _curriculumTagAliasToCode = {
  'criticalthinking': 'CC-CTP',
  'problemsolving': 'CC-CTP',
  'criticalthinkingandproblemsolving': 'CC-CTP',
  'communication': 'CC-COM',
  'collaboration': 'CC-COM',
  'communicationandcollaboration': 'CC-COM',
  'creativity': 'CC-IMC',
  'imagination': 'CC-IMC',
  'creativityandimagination': 'CC-IMC',
  'creativityimagination': 'CC-IMC',
  'imaginationandcreativity': 'CC-IMC',
  'environmentaleducation': 'PCI-ENV',
  'healtheducation': 'PCI-HHN',
  'healthhygieneandnutrition': 'PCI-HHN',
  'lifeskills': 'PCI-LSV',
  'lifeskillsandvalueseducation': 'PCI-LSV',
  'safetyanddisasterriskreduction': 'PCI-SDR',
  'civicandsocialresponsibility': 'PCI-CSR',
};

CurriculumTagEntity? findCurriculumTagByToken(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
  String token,
) {
  final clean = token.trim();
  if (clean.isEmpty) return null;
  final pool = effectiveCurriculumTags(catalog, kind);
  final lower = clean.toLowerCase();
  final compact = _catalogLookupKey(clean);
  for (final item in pool) {
    if (item.id.toLowerCase() == lower ||
        item.code.toLowerCase() == lower ||
        item.name.toLowerCase() == lower ||
        _catalogLookupKey(item.code) == compact ||
        _catalogLookupKey(item.name) == compact) {
      return item;
    }
  }
  final aliasCode = _curriculumTagAliasToCode[compact];
  if (aliasCode != null) {
    for (final item in pool) {
      if (item.code.toUpperCase() == aliasCode) return item;
    }
  }
  return null;
}

/// Maps typed names, ids or codes to catalog codes. Names that contain a comma
/// (for example "Health, Hygiene & Nutrition") are kept whole; a cell like
/// "CC-CTP, CC-COM" is split when every part is a known tag.
({List<String> canonical, List<String> unmatched})
    canonicalizeCurriculumTagTokens(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
  Iterable<String> tokens,
) {
  final expanded = <String>[];
  for (final raw in tokens) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (findCurriculumTagByToken(catalog, kind, trimmed) == null &&
        trimmed.contains(',')) {
      final parts = trimmed
          .split(',')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.isNotEmpty &&
          parts.every(
            (p) => findCurriculumTagByToken(catalog, kind, p) != null,
          )) {
        expanded.addAll(parts);
        continue;
      }
    }
    expanded.add(trimmed);
  }

  final out = <String>[];
  final seen = <String>{};
  final unmatched = <String>[];
  for (final token in expanded) {
    final match = findCurriculumTagByToken(catalog, kind, token);
    final value = match != null ? match.code : token;
    if (seen.add(value.toLowerCase())) {
      out.add(value);
    }
    if (match == null) {
      unmatched.add(token);
    }
  }
  return (canonical: out, unmatched: unmatched);
}

/// Single-value form used by diary entries: returns the catalog code, or the
/// trimmed input when it is not a registered tag (legacy free text).
String curriculumTagCodeFor(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
  String? token,
) {
  final clean = (token ?? '').trim();
  if (clean.isEmpty) return '';
  final match = findCurriculumTagByToken(catalog, kind, clean);
  return match != null ? match.code : clean;
}

String formatCurriculumTagLabel(
  String token,
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
) {
  final match = findCurriculumTagByToken(catalog, kind, token);
  if (match == null) return token.trim();
  return '${match.code} · ${match.name}';
}

/// Display name for a stored code (or legacy name). Falls back to the raw text.
String formatCurriculumTagName(
  String? token,
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
) {
  final clean = (token ?? '').trim();
  if (clean.isEmpty) return '';
  final match = findCurriculumTagByToken(catalog, kind, clean);
  return match?.name ?? clean;
}

List<String> resolveCurriculumTagNames(
  Iterable<String> tokens,
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
) =>
    tokens
        .map((t) => formatCurriculumTagName(t, catalog, kind))
        .where((s) => s.isNotEmpty)
        .toList();

/// Picks a sensible default code for dropdowns.
String defaultCurriculumTagCode(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind, {
  String? preferCode,
}) {
  final pool = effectiveCurriculumTags(catalog, kind);
  if (pool.isEmpty) return '';
  if (preferCode != null) {
    final hit = pool
        .where((t) => t.code.toUpperCase() == preferCode.toUpperCase())
        .firstOrNull;
    if (hit != null) return hit.code;
  }
  return pool.first.code;
}

// ---------------------------------------------------------------------------
// Reusable Rubric Descriptor catalog helpers (EE, ME, AE, BE)
// ---------------------------------------------------------------------------

int compareRubricDescriptors(
  RubricDescriptorEntity a,
  RubricDescriptorEntity b,
) {
  final byLevel = a.level.index.compareTo(b.level.index);
  return byLevel != 0 ? byLevel : a.code.compareTo(b.code);
}

bool isBuiltInRubricDescriptorId(String id) =>
    defaultRubricDescriptors.any((d) => d.id == id);

List<RubricDescriptorEntity> mergeRubricDescriptorsWithDefaults(
  Iterable<RubricDescriptorEntity> stored,
) {
  final byId = <String, RubricDescriptorEntity>{
    for (final d in defaultRubricDescriptors) d.id: d,
  };
  for (final s in stored) {
    byId[s.id] = s;
  }
  return byId.values.toList()..sort(compareRubricDescriptors);
}

List<RubricDescriptorEntity> rubricDescriptorsForLevel(
  Iterable<RubricDescriptorEntity> catalog,
  RubricLevel level,
) =>
    [
      for (final r in catalog)
        if (r.level == level) r,
    ];

List<RubricDescriptorEntity> effectiveRubricDescriptors(
  List<RubricDescriptorEntity> catalog,
  RubricLevel level,
) {
  final live = rubricDescriptorsForLevel(catalog, level);
  return live.isNotEmpty
      ? live
      : rubricDescriptorsForLevel(defaultRubricDescriptors, level);
}

RubricDescriptorEntity? findRubricDescriptorByToken(
  List<RubricDescriptorEntity> catalog,
  RubricLevel level,
  String token,
) {
  final clean = token.trim();
  if (clean.isEmpty) return null;
  final pool = effectiveRubricDescriptors(catalog, level);
  final lower = clean.toLowerCase();
  final compact = _catalogLookupKey(clean);
  for (final item in pool) {
    if (item.id.toLowerCase() == lower ||
        item.code.toLowerCase() == lower ||
        (item.title.trim().isNotEmpty && item.title.toLowerCase() == lower) ||
        item.description.toLowerCase() == lower ||
        _catalogLookupKey(item.code) == compact ||
        (item.title.trim().isNotEmpty &&
            _catalogLookupKey(item.title) == compact) ||
        _catalogLookupKey(item.description) == compact) {
      return item;
    }
  }
  return null;
}

bool _looksLikeUnregisteredRubricCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.contains(' ')) return false;
  return RegExp(r'^(RUB-|[A-Z]{2}-[A-Z0-9-]+$)', caseSensitive: false)
          .hasMatch(trimmed) &&
      trimmed.length <= 32;
}

({String canonical, bool matched, bool looksLikeCode}) canonicalizeRubricToken(
  List<RubricDescriptorEntity> catalog,
  RubricLevel level,
  String raw,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (canonical: '', matched: true, looksLikeCode: false);
  }
  final match = findRubricDescriptorByToken(catalog, level, trimmed);
  if (match != null) {
    return (canonical: match.code, matched: true, looksLikeCode: false);
  }
  return (
    canonical: trimmed,
    matched: false,
    looksLikeCode: _looksLikeUnregisteredRubricCode(trimmed),
  );
}

String? resolveRubricDescription(
  String? token,
  List<RubricDescriptorEntity> catalog,
  RubricLevel level,
) {
  final clean = (token ?? '').trim();
  if (clean.isEmpty) return null;
  final match = findRubricDescriptorByToken(catalog, level, clean);
  if (match != null) {
    final desc = match.description.trim();
    return desc.isNotEmpty ? desc : match.displayHeading;
  }
  return clean;
}

bool isRegisteredRubricToken(
  String? token,
  List<RubricDescriptorEntity> catalog,
  RubricLevel level,
) {
  final clean = (token ?? '').trim();
  if (clean.isEmpty) return false;
  return findRubricDescriptorByToken(catalog, level, clean) != null;
}

String formatRubricDescriptorOptionLabel(RubricDescriptorEntity item) {
  final heading = item.title.trim();
  if (heading.isNotEmpty) {
    return '${item.code} · $heading';
  }
  return '${item.code} · ${item.description}';
}

extension IterableFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
