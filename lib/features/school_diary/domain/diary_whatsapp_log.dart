import 'package:cloud_firestore/cloud_firestore.dart';

enum DiaryWhatsAppStatus {
  pending,
  sent,
  failed,
  skipped;

  static DiaryWhatsAppStatus fromRaw(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'sent':
        return DiaryWhatsAppStatus.sent;
      case 'failed':
        return DiaryWhatsAppStatus.failed;
      case 'skipped':
        return DiaryWhatsAppStatus.skipped;
      case 'pending':
      default:
        return DiaryWhatsAppStatus.pending;
    }
  }

  String get label {
    switch (this) {
      case DiaryWhatsAppStatus.sent:
        return 'WhatsApp Sent';
      case DiaryWhatsAppStatus.failed:
        return 'WhatsApp Failed';
      case DiaryWhatsAppStatus.skipped:
        return 'WhatsApp Skipped';
      case DiaryWhatsAppStatus.pending:
        return 'WhatsApp Pending';
    }
  }
}

class DiaryWhatsAppLog {
  const DiaryWhatsAppLog({
    required this.entryId,
    required this.learnerId,
    required this.classroomId,
    required this.status,
    this.maskedPhone,
    this.messageId,
    this.attempts = 0,
    this.errorMessage,
    this.sentAt,
    this.updatedAt,
  });

  final String entryId;
  final String learnerId;
  final String classroomId;
  final DiaryWhatsAppStatus status;
  final String? maskedPhone;
  final String? messageId;
  final int attempts;
  final String? errorMessage;
  final DateTime? sentAt;
  final DateTime? updatedAt;

  bool get canRetry {
    if (status == DiaryWhatsAppStatus.failed ||
        status == DiaryWhatsAppStatus.skipped) {
      return true;
    }
    if (status == DiaryWhatsAppStatus.pending && updatedAt != null) {
      return DateTime.now().difference(updatedAt!) >
          const Duration(minutes: 2);
    }
    return false;
  }

  factory DiaryWhatsAppLog.fromMap(String id, Map<String, dynamic> map) {
    return DiaryWhatsAppLog(
      entryId: (map['entryId'] as String?)?.trim().isNotEmpty == true
          ? (map['entryId'] as String).trim()
          : id,
      learnerId: map['learnerId'] as String? ?? '',
      classroomId: map['classroomId'] as String? ?? '',
      status: DiaryWhatsAppStatus.fromRaw(map['status']),
      maskedPhone: (map['maskedPhone'] as String?)?.trim().isNotEmpty == true
          ? (map['maskedPhone'] as String).trim()
          : null,
      messageId: (map['messageId'] as String?)?.trim().isNotEmpty == true
          ? (map['messageId'] as String).trim()
          : null,
      attempts: (map['attempts'] as num?)?.toInt() ?? 0,
      errorMessage: (map['errorMessage'] as String?)?.trim().isNotEmpty == true
          ? (map['errorMessage'] as String).trim()
          : null,
      sentAt: _parseTimestamp(map['sentAt']),
      updatedAt: _parseTimestamp(map['updatedAt']),
    );
  }

  factory DiaryWhatsAppLog.fromRetryResponse({
    required String entryId,
    required String learnerId,
    required String classroomId,
    required int previousAttempts,
    required Map<String, dynamic> json,
  }) {
    return DiaryWhatsAppLog(
      entryId: entryId,
      learnerId: learnerId,
      classroomId: classroomId,
      status: DiaryWhatsAppStatus.fromRaw(json['status']),
      maskedPhone: (json['maskedPhone'] as String?)?.trim().isNotEmpty == true
          ? (json['maskedPhone'] as String).trim()
          : null,
      messageId: (json['messageId'] as String?)?.trim().isNotEmpty == true
          ? (json['messageId'] as String).trim()
          : null,
      attempts: previousAttempts + 1,
      errorMessage: (json['errorMessage'] as String?)?.trim().isNotEmpty == true
          ? (json['errorMessage'] as String).trim()
          : null,
      updatedAt: DateTime.now(),
    );
  }

  static DateTime? _parseTimestamp(Object? raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }
}
