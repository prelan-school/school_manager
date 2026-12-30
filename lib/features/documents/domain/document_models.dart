import 'package:cloud_firestore/cloud_firestore.dart';

enum IssuedDocumentType {
  admissionLetter('admission_letter', 'Admission Letter'),
  leavingCertificate('leaving_certificate', 'Leaving Certificate'),
  transferCertificate('transfer_certificate', 'Transfer Certificate'),
  feeReceipt('fee_receipt', 'Fee Receipt'),
  reportCard('report_card', 'Report Card');

  const IssuedDocumentType(this.key, this.label);
  final String key;
  final String label;

  static IssuedDocumentType fromKey(String? raw) {
    return IssuedDocumentType.values.firstWhere(
      (t) => t.key == raw,
      orElse: () => IssuedDocumentType.admissionLetter,
    );
  }
}

class IssuedDocumentEntity {
  const IssuedDocumentEntity({
    required this.id,
    required this.docType,
    required this.referenceNo,
    required this.title,
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.classroomName,
    required this.academicYear,
    required this.issueDate,
    required this.issuedBy,
    required this.payload,
    this.summary,
    this.issuedAt,
  });

  final String id;
  final IssuedDocumentType docType;
  final String referenceNo;
  final String title;
  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String classroomName;
  final String academicYear;
  final String issueDate;
  final String issuedBy;
  final String? summary;
  final Map<String, dynamic> payload;
  final DateTime? issuedAt;

  static String buildReferenceNo({
    required IssuedDocumentType docType,
    required String academicYear,
    required DateTime now,
  }) {
    final prefix = switch (docType) {
      IssuedDocumentType.admissionLetter => 'ADM',
      IssuedDocumentType.leavingCertificate => 'LVC',
      IssuedDocumentType.transferCertificate => 'TRF',
      IssuedDocumentType.feeReceipt => 'RCP',
      IssuedDocumentType.reportCard => 'RPT',
    };
    final yr = academicYear.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final tail = '${now.millisecondsSinceEpoch % 100000}'.padLeft(5, '0');
    return '$prefix-${yr.isEmpty ? now.year : yr}-$tail';
  }

  factory IssuedDocumentEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return IssuedDocumentEntity(
      id: id,
      docType: IssuedDocumentType.fromKey(map['docType'] as String?),
      referenceNo: (map['referenceNo'] as String? ?? id).trim(),
      title: (map['title'] as String? ?? 'School Document').trim(),
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? 'Learner').trim(),
      admissionNo: (map['admissionNo'] as String? ?? '').trim(),
      classroomName: (map['classroomName'] as String? ?? 'Class').trim(),
      academicYear: (map['academicYear'] as String? ?? '').trim(),
      issueDate: (map['issueDate'] as String? ?? '').trim(),
      issuedBy: (map['issuedBy'] as String? ?? 'Admin').trim(),
      summary: (map['summary'] as String?)?.trim(),
      payload: Map<String, dynamic>.from(
        map['payload'] as Map<dynamic, dynamic>? ?? const {},
      ),
      issuedAt: parseTs(map['issuedAt']),
    );
  }

  Map<String, dynamic> toCreateFirestoreMap() {
    final map = <String, dynamic>{
      'docType': docType.key,
      'referenceNo': referenceNo.trim(),
      'title': title.trim(),
      'learnerId': learnerId.trim(),
      'learnerName':
          learnerName.trim().isNotEmpty ? learnerName.trim() : 'Learner',
      'admissionNo': admissionNo.trim(),
      'classroomName':
          classroomName.trim().isNotEmpty ? classroomName.trim() : 'Class',
      'academicYear': academicYear.trim(),
      'issueDate': issueDate.trim(),
      'issuedBy': issuedBy.trim().isNotEmpty ? issuedBy.trim() : 'Admin',
      'payload': payload,
      'issuedAt': FieldValue.serverTimestamp(),
    };
    if (summary != null && summary!.trim().isNotEmpty) {
      map['summary'] = summary!.trim();
    }
    return map;
  }
}
