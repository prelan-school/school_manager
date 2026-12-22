import 'package:cloud_firestore/cloud_firestore.dart';

enum BookAssignmentStatus {
  given('given', 'Given'),
  returned('returned', 'Returned'),
  lost('lost', 'Lost');

  const BookAssignmentStatus(this.key, this.label);
  final String key;
  final String label;

  static BookAssignmentStatus fromKey(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final value in BookAssignmentStatus.values) {
      if (value.key == clean) return value;
    }
    return BookAssignmentStatus.given;
  }
}

enum BookReturnCondition {
  good('good', 'Good'),
  worn('worn', 'Worn'),
  damaged('damaged', 'Damaged');

  const BookReturnCondition(this.key, this.label);
  final String key;
  final String label;

  static BookReturnCondition? tryParse(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    if (clean.isEmpty) return null;
    for (final value in BookReturnCondition.values) {
      if (value.key == clean) return value;
    }
    return null;
  }
}

/// Normalizes a book title for case-, spacing-, and punctuation-insensitive
/// uniqueness checking and Firestore document IDs.
String normalizeBookTitleDisplay(String raw) {
  return raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}

String buildBookTitleKey(String raw) {
  final collapsed = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (collapsed.isEmpty) return '';
  return collapsed.length > 120 ? collapsed.substring(0, 120) : collapsed;
}

/// Normalizes a physical copy SKU for conflict checking and lock document IDs.
String normalizeBookSkuKey(String raw) {
  final collapsed = raw
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (collapsed.isEmpty) return '';
  return collapsed.length > 120 ? collapsed.substring(0, 120) : collapsed;
}

DateTime? _parseFirestoreDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}

String formatBookDate(DateTime? dt) {
  if (dt == null) return 'Pending sync';
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

class BookTitleEntity {
  const BookTitleEntity({
    required this.id,
    required this.title,
    required this.normalizedTitle,
    required this.gradeLevel,
    required this.learningArea,
    this.subjectId,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
  });

  final String id;
  final String title;
  final String normalizedTitle;
  final String gradeLevel;
  final String learningArea;
  final String? subjectId;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;

  BookTitleEntity copyWith({
    String? gradeLevel,
    String? learningArea,
    String? subjectId,
    bool clearSubjectId = false,
    DateTime? updatedAt,
  }) {
    return BookTitleEntity(
      id: id,
      title: title,
      normalizedTitle: normalizedTitle,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      learningArea: learningArea ?? this.learningArea,
      subjectId: clearSubjectId ? null : (subjectId ?? this.subjectId),
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy,
    );
  }

  factory BookTitleEntity.fromMap(String id, Map<String, dynamic> map) {
    final title = (map['title'] as String? ?? '').trim();
    return BookTitleEntity(
      id: id,
      title: title,
      normalizedTitle:
          (map['normalizedTitle'] as String?)?.trim() ??
          normalizeBookTitleDisplay(title),
      gradeLevel: (map['gradeLevel'] as String? ?? '').trim(),
      learningArea: (map['learningArea'] as String? ?? '').trim(),
      subjectId: (map['subjectId'] as String?)?.trim().isNotEmpty == true
          ? (map['subjectId'] as String).trim()
          : null,
      createdAt: _parseFirestoreDate(map['createdAt']),
      updatedAt: _parseFirestoreDate(map['updatedAt']),
      createdBy: (map['createdBy'] as String?)?.trim(),
    );
  }
}

class BookAssignmentEntity {
  const BookAssignmentEntity({
    required this.id,
    required this.titleId,
    required this.title,
    required this.gradeLevel,
    required this.learningArea,
    required this.sku,
    required this.skuKey,
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.classroomId,
    required this.status,
    this.receivedDate,
    this.returnedDate,
    this.condition,
    this.notes = '',
    this.issuedBy,
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String titleId;
  final String title;
  final String gradeLevel;
  final String learningArea;
  final String sku;
  final String skuKey;
  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String classroomId;
  final BookAssignmentStatus status;

  /// Server-verified Firestore Timestamp recorded when the book is issued.
  final DateTime? receivedDate;

  /// Server-verified Firestore Timestamp recorded when the book is returned.
  final DateTime? returnedDate;
  final BookReturnCondition? condition;
  final String notes;
  final String? issuedBy;
  final String? updatedBy;
  final DateTime? updatedAt;

  BookAssignmentEntity copyWith({
    BookAssignmentStatus? status,
    DateTime? returnedDate,
    bool clearReturnedDate = false,
    BookReturnCondition? condition,
    bool clearCondition = false,
    String? notes,
    String? updatedBy,
    DateTime? updatedAt,
  }) {
    return BookAssignmentEntity(
      id: id,
      titleId: titleId,
      title: title,
      gradeLevel: gradeLevel,
      learningArea: learningArea,
      sku: sku,
      skuKey: skuKey,
      learnerId: learnerId,
      learnerName: learnerName,
      admissionNo: admissionNo,
      classroomId: classroomId,
      status: status ?? this.status,
      receivedDate: receivedDate,
      returnedDate: clearReturnedDate
          ? null
          : (returnedDate ?? this.returnedDate),
      condition: clearCondition ? null : (condition ?? this.condition),
      notes: notes ?? this.notes,
      issuedBy: issuedBy,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory BookAssignmentEntity.fromMap(String id, Map<String, dynamic> map) {
    final sku = (map['sku'] as String? ?? '').trim();
    return BookAssignmentEntity(
      id: id,
      titleId: (map['titleId'] as String? ?? '').trim(),
      title: (map['title'] as String? ?? '').trim(),
      gradeLevel: (map['gradeLevel'] as String? ?? '').trim(),
      learningArea: (map['learningArea'] as String? ?? '').trim(),
      sku: sku,
      skuKey: (map['skuKey'] as String?)?.trim() ?? normalizeBookSkuKey(sku),
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? '').trim(),
      admissionNo: (map['admissionNo'] as String? ?? '').trim(),
      classroomId: (map['classroomId'] as String? ?? '').trim(),
      status: BookAssignmentStatus.fromKey(map['status'] as String?),
      receivedDate: _parseFirestoreDate(map['receivedDate']),
      returnedDate: _parseFirestoreDate(map['returnedDate']),
      condition: BookReturnCondition.tryParse(map['condition'] as String?),
      notes: (map['notes'] as String? ?? '').trim(),
      issuedBy: (map['issuedBy'] as String?)?.trim(),
      updatedBy: (map['updatedBy'] as String?)?.trim(),
      updatedAt: _parseFirestoreDate(map['updatedAt']),
    );
  }
}
