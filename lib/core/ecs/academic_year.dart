enum AcademicYearStatus {
  active('active', 'Active'),
  planned('planned', 'Planned'),
  archived('archived', 'Archived');

  const AcademicYearStatus(this.key, this.label);
  final String key;
  final String label;

  static AcademicYearStatus fromKey(String? raw) {
    return AcademicYearStatus.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => AcademicYearStatus.planned,
    );
  }
}

class AcademicYearEntity {
  const AcademicYearEntity({
    required this.year,
    required this.label,
    required this.status,
    this.activeTerm = 'Term 1',
    this.createdAt,
    this.updatedAt,
    this.updatedBy,
  });

  final String year; // YYYY e.g. '2026', '2027'
  final String label;
  final AcademicYearStatus status;
  final String activeTerm;
  final String? createdAt;
  final String? updatedAt;
  final String? updatedBy;

  AcademicYearEntity copyWith({
    String? year,
    String? label,
    AcademicYearStatus? status,
    String? activeTerm,
    String? createdAt,
    String? updatedAt,
    String? updatedBy,
  }) {
    return AcademicYearEntity(
      year: year ?? this.year,
      label: label ?? this.label,
      status: status ?? this.status,
      activeTerm: activeTerm ?? this.activeTerm,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }

  factory AcademicYearEntity.fromMap(String id, Map<String, dynamic> map) {
    final normalizedYear = normalizeAcademicYear(
      (map['year'] as String?) ?? id,
      fallback: id,
    );
    return AcademicYearEntity(
      year: normalizedYear,
      label: (map['label'] as String?)?.trim().isNotEmpty == true
          ? (map['label'] as String).trim()
          : 'Academic Year $normalizedYear',
      status: AcademicYearStatus.fromKey(map['status'] as String?),
      activeTerm: (map['activeTerm'] as String?)?.trim().isNotEmpty == true
          ? (map['activeTerm'] as String).trim()
          : 'Term 1',
      createdAt: map['createdAt'] as String?,
      updatedAt: map['updatedAt'] as String?,
      updatedBy: map['updatedBy'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'year': year,
        'label': label,
        'status': status.key,
        'activeTerm': activeTerm,
        if (createdAt != null) 'createdAt': createdAt,
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (updatedBy != null) 'updatedBy': updatedBy,
      };
}

final RegExp _academicYearRegex = RegExp(r'^20[0-9]{2}$');

bool isValidAcademicYearId(String raw) => _academicYearRegex.hasMatch(raw.trim());

String normalizeAcademicYear(String? raw, {String fallback = '2026'}) {
  final trimmed = (raw ?? '').trim();
  if (_academicYearRegex.hasMatch(trimmed)) {
    return trimmed;
  }
  final match = RegExp(r'(20[0-9]{2})').firstMatch(trimmed);
  if (match != null) {
    return match.group(1)!;
  }
  return _academicYearRegex.hasMatch(fallback) ? fallback : '2026';
}

String inferAcademicYearFromIsoDate(
  String? dateOrTimestamp, {
  String fallback = '2026',
}) {
  final raw = (dateOrTimestamp ?? '').trim();
  if (raw.length >= 4) {
    final prefix = raw.substring(0, 4);
    if (_academicYearRegex.hasMatch(prefix)) {
      return prefix;
    }
  }
  return normalizeAcademicYear(fallback);
}

List<AcademicYearEntity> sortAcademicYearsDescending(
  Iterable<AcademicYearEntity> years,
) {
  final list = years.toList()
    ..sort((a, b) => b.year.compareTo(a.year));
  return list;
}

const List<AcademicYearEntity> defaultAcademicYears = [
  AcademicYearEntity(
    year: '2027',
    label: 'Academic Year 2027',
    status: AcademicYearStatus.planned,
    activeTerm: 'Term 1',
  ),
  AcademicYearEntity(
    year: '2026',
    label: 'Academic Year 2026',
    status: AcademicYearStatus.active,
    activeTerm: 'Term 1',
  ),
  AcademicYearEntity(
    year: '2025',
    label: 'Academic Year 2025',
    status: AcademicYearStatus.archived,
    activeTerm: 'Term 3',
  ),
];
