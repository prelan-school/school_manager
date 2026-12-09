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

extension IterableFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
