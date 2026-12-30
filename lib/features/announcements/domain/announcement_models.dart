import 'package:cloud_firestore/cloud_firestore.dart';

enum AnnouncementAudience {
  all('all', 'All School'),
  staff('staff', 'Staff Only'),
  grade('grade', 'Grade Level'),
  classroom('classroom', 'Classroom');

  const AnnouncementAudience(this.key, this.label);
  final String key;
  final String label;

  static AnnouncementAudience fromKey(String? raw) {
    return AnnouncementAudience.values.firstWhere(
      (a) => a.key == raw,
      orElse: () => AnnouncementAudience.all,
    );
  }
}

class AnnouncementEntity {
  const AnnouncementEntity({
    required this.id,
    required this.title,
    required this.body,
    required this.audience,
    required this.pinned,
    required this.requiresAck,
    required this.authorUid,
    required this.authorName,
    required this.authorRole,
    required this.createdAt,
    required this.updatedAt,
    this.targetGrade,
    this.targetClassroomId,
  });

  final String id;
  final String title;
  final String body;
  final AnnouncementAudience audience;
  final String? targetGrade;
  final String? targetClassroomId;
  final bool pinned;
  final bool requiresAck;
  final String authorUid;
  final String authorName;
  final String authorRole;
  final DateTime createdAt;
  final DateTime updatedAt;

  AnnouncementEntity copyWith({
    String? id,
    String? title,
    String? body,
    AnnouncementAudience? audience,
    String? targetGrade,
    bool clearTargetGrade = false,
    String? targetClassroomId,
    bool clearTargetClassroomId = false,
    bool? pinned,
    bool? requiresAck,
    String? authorUid,
    String? authorName,
    String? authorRole,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AnnouncementEntity(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      audience: audience ?? this.audience,
      targetGrade: clearTargetGrade ? null : (targetGrade ?? this.targetGrade),
      targetClassroomId: clearTargetClassroomId
          ? null
          : (targetClassroomId ?? this.targetClassroomId),
      pinned: pinned ?? this.pinned,
      requiresAck: requiresAck ?? this.requiresAck,
      authorUid: authorUid ?? this.authorUid,
      authorName: authorName ?? this.authorName,
      authorRole: authorRole ?? this.authorRole,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory AnnouncementEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
      return DateTime.now();
    }

    final cleanGrade = (map['targetGrade'] as String?)?.trim();
    final cleanClass = (map['targetClassroomId'] as String?)?.trim();
    return AnnouncementEntity(
      id: id,
      title: (map['title'] as String? ?? '').trim(),
      body: (map['body'] as String? ?? '').trim(),
      audience: AnnouncementAudience.fromKey(map['audience'] as String?),
      targetGrade: (cleanGrade?.isNotEmpty ?? false) ? cleanGrade : null,
      targetClassroomId: (cleanClass?.isNotEmpty ?? false) ? cleanClass : null,
      pinned: map['pinned'] as bool? ?? false,
      requiresAck: map['requiresAck'] as bool? ?? false,
      authorUid: (map['authorUid'] as String? ?? '').trim(),
      authorName: (map['authorName'] as String? ?? 'Staff').trim(),
      authorRole: (map['authorRole'] as String? ?? 'admin').trim(),
      createdAt: parseTs(map['createdAt']),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  /// Create payload matching `firestore.rules` `isValidAnnouncement` strictly.
  Map<String, dynamic> toCreateFirestoreMap() {
    final map = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'audience': audience.key,
      'pinned': pinned,
      'requiresAck': requiresAck,
      'authorUid': authorUid.trim(),
      'authorName': authorName.trim().isNotEmpty ? authorName.trim() : 'Staff',
      'authorRole': authorRole == 'teacher' ? 'teacher' : 'admin',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (audience == AnnouncementAudience.grade &&
        (targetGrade?.trim().isNotEmpty ?? false)) {
      map['targetGrade'] = targetGrade!.trim();
    }
    if (audience == AnnouncementAudience.classroom &&
        (targetClassroomId?.trim().isNotEmpty ?? false)) {
      map['targetClassroomId'] = targetClassroomId!.trim();
    }
    return map;
  }

  /// Partial update payload preserving `authorUid` and server `createdAt`.
  Map<String, dynamic> toUpdateFirestoreMap() {
    final map = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'audience': audience.key,
      'pinned': pinned,
      'requiresAck': requiresAck,
      'targetGrade': audience == AnnouncementAudience.grade &&
              (targetGrade?.trim().isNotEmpty ?? false)
          ? targetGrade!.trim()
          : null,
      'targetClassroomId': audience == AnnouncementAudience.classroom &&
              (targetClassroomId?.trim().isNotEmpty ?? false)
          ? targetClassroomId!.trim()
          : null,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    return map;
  }

  String toWhatsAppText(String schoolName) {
    final buf = StringBuffer()
      ..writeln('$schoolName - Circular')
      ..writeln(title.trim())
      ..writeln('')
      ..writeln(body.trim())
      ..writeln('')
      ..writeln('Posted by: ${authorName.trim()}');
    return buf.toString().trim();
  }
}

class AnnouncementAckEntity {
  const AnnouncementAckEntity({
    required this.uid,
    required this.userName,
    required this.userRole,
    required this.acknowledgedAt,
  });

  final String uid;
  final String userName;
  final String userRole;
  final DateTime acknowledgedAt;

  factory AnnouncementAckEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
      return DateTime.now();
    }

    return AnnouncementAckEntity(
      uid: (map['uid'] as String? ?? id).trim(),
      userName: (map['userName'] as String? ?? 'User').trim(),
      userRole: (map['userRole'] as String? ?? 'parent').trim(),
      acknowledgedAt: parseTs(map['acknowledgedAt']),
    );
  }
}

String formatAnnouncementDate(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
