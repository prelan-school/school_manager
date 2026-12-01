class ArchivedRecord<T> {
  const ArchivedRecord({
    required this.id,
    required this.entity,
    required this.archivedAt,
    required this.archivedBy,
    required this.archivedByUid,
    required this.archiveReason,
    required this.sourceCollection,
  });

  final String id;
  final T entity;
  final String archivedAt;
  final String archivedBy;
  final String archivedByUid;
  final String archiveReason;
  final String sourceCollection;

  String get archivedDatePart =>
      archivedAt.length >= 10 ? archivedAt.substring(0, 10) : archivedAt;

  Map<String, dynamic> toArchiveMap(Map<String, dynamic> Function(T) entityToMap) {
    return {
      ...entityToMap(entity),
      'archivedAt': archivedAt,
      'archivedBy': archivedBy,
      'archivedByUid': archivedByUid,
      'archiveReason': archiveReason,
      'sourceCollection': sourceCollection,
    };
  }

  static ArchivedRecord<T> fromArchiveMap<T>(
    String id,
    Map<String, dynamic> map, {
    required String defaultSourceCollection,
    required T Function(String id, Map<String, dynamic> data) entityFromMap,
  }) {
    return ArchivedRecord<T>(
      id: id,
      entity: entityFromMap(id, map),
      archivedAt: map['archivedAt'] as String? ?? '',
      archivedBy: map['archivedBy'] as String? ?? 'Administrator',
      archivedByUid: map['archivedByUid'] as String? ?? '',
      archiveReason: map['archiveReason'] as String? ?? 'Archived',
      sourceCollection:
          map['sourceCollection'] as String? ?? defaultSourceCollection,
    );
  }
}
