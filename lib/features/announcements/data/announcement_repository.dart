import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../core/ecs/school_entity.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/announcement_models.dart';

class AnnouncementState {
  const AnnouncementState({
    this.items = const [],
    this.myAckedIds = const {},
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<AnnouncementEntity> items;
  final Set<String> myAckedIds;
  final bool loading;
  final bool loaded;
  final String? error;

  AnnouncementState copyWith({
    List<AnnouncementEntity>? items,
    Set<String>? myAckedIds,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return AnnouncementState(
      items: items ?? this.items,
      myAckedIds: myAckedIds ?? this.myAckedIds,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

List<AnnouncementEntity> _sortAnnouncements(List<AnnouncementEntity> source) {
  final next = List<AnnouncementEntity>.from(source);
  next.sort((a, b) {
    if (a.pinned != b.pinned) {
      return a.pinned ? -1 : 1;
    }
    return b.createdAt.compareTo(a.createdAt);
  });
  return next;
}

class AnnouncementRepository extends StateNotifier<AnnouncementState> {
  AnnouncementRepository({
    required FirebaseFirestore? db,
    required AuthUser? currentUser,
    required bool firebaseReady,
  })  : _db = db,
        _currentUser = currentUser,
        _firebaseReady = firebaseReady,
        super(const AnnouncementState());

  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final bool _firebaseReady;

  bool get isLive => _firebaseReady && _db != null;

  String get _actorName {
    final name = _currentUser?.displayName.trim() ?? '';
    return name.isNotEmpty ? name : 'School User';
  }

  String get _actorRoleKey => _currentUser?.role.key ?? PortalRole.parent.key;

  Future<void> loadAnnouncements({bool forceRefresh = false}) async {
    if (!forceRefresh && state.loaded) return;
    if (!isLive) {
      state = state.copyWith(loading: false, loaded: true, clearError: true);
      return;
    }
    final user = _currentUser;
    if (user == null) return;

    state = state.copyWith(loading: true, clearError: true);
    try {
      final col = _db!.collection('announcements');
      final QuerySnapshot<Map<String, dynamic>> snap;
      if (user.role == PortalRole.parent) {
        // Matches firestore.rules list predicate so parent reads never fail.
        snap = await col
            .where('audience', whereIn: const ['all', 'grade', 'classroom'])
            .limit(100)
            .get();
      } else {
        snap = await col
            .orderBy('pinned', descending: true)
            .orderBy('createdAt', descending: true)
            .limit(100)
            .get();
      }

      final parsed = _sortAnnouncements([
        for (final doc in snap.docs)
          AnnouncementEntity.fromMap(doc.id, doc.data()),
      ]);

      final ackedIds = Set<String>.from(state.myAckedIds);
      final needAckCheck = parsed.where((a) => a.requiresAck).toList();
      if (needAckCheck.isNotEmpty && user.uid.isNotEmpty) {
        await Future.wait(
          needAckCheck.map((item) async {
            try {
              final ackDoc = await col
                  .doc(item.id)
                  .collection('acks')
                  .doc(user.uid)
                  .get();
              if (ackDoc.exists) {
                ackedIds.add(item.id);
              }
            } catch (_) {}
          }),
        );
      }

      if (!mounted) return;
      state = state.copyWith(
        items: parsed,
        myAckedIds: ackedIds,
        loading: false,
        loaded: true,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load announcements: $err',
      );
    }
  }

  Future<String?> createAnnouncement({
    required String title,
    required String body,
    required AnnouncementAudience audience,
    String? targetGrade,
    String? targetClassroomId,
    required bool pinned,
    required bool requiresAck,
  }) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent) {
      return 'Only school staff can post announcements.';
    }
    if (user.role == PortalRole.teacher &&
        (audience != AnnouncementAudience.classroom ||
            (targetClassroomId?.trim().isEmpty ?? true))) {
      return 'Teachers can only post classroom announcements with a target class.';
    }

    final cleanTitle = title.trim();
    final cleanBody = body.trim();
    if (cleanTitle.isEmpty || cleanBody.isEmpty) {
      return 'Title and message body are required.';
    }

    final now = DateTime.now();
    final draft = AnnouncementEntity(
      id: isLive
          ? _db!.collection('announcements').doc().id
          : 'ann_${now.microsecondsSinceEpoch}',
      title: cleanTitle,
      body: cleanBody,
      audience: audience,
      targetGrade: audience == AnnouncementAudience.grade
          ? targetGrade?.trim()
          : null,
      targetClassroomId: audience == AnnouncementAudience.classroom
          ? targetClassroomId?.trim()
          : null,
      pinned: pinned,
      requiresAck: requiresAck,
      authorUid: user.uid,
      authorName: _actorName,
      authorRole: user.role == PortalRole.teacher ? 'teacher' : 'admin',
      createdAt: now,
      updatedAt: now,
    );

    if (isLive) {
      try {
        await _db!
            .collection('announcements')
            .doc(draft.id)
            .set(draft.toCreateFirestoreMap());
      } catch (err) {
        return 'Failed to publish announcement: $err';
      }
    }

    if (mounted) {
      state = state.copyWith(
        items: _sortAnnouncements([draft, ...state.items]),
        clearError: true,
      );
    }
    return null;
  }

  Future<String?> updateAnnouncement(AnnouncementEntity updated) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent) {
      return 'Only school staff can edit announcements.';
    }
    if (user.role == PortalRole.teacher &&
        (updated.authorUid != user.uid ||
            updated.audience != AnnouncementAudience.classroom ||
            (updated.targetClassroomId?.trim().isEmpty ?? true))) {
      return 'Teachers can only edit their own classroom announcements.';
    }

    final normalized = updated.copyWith(updatedAt: DateTime.now());
    if (isLive) {
      try {
        await _db!
            .collection('announcements')
            .doc(normalized.id)
            .update(normalized.toUpdateFirestoreMap());
      } catch (err) {
        return 'Failed to update announcement: $err';
      }
    }

    if (mounted) {
      final next = [
        for (final item in state.items)
          if (item.id == normalized.id) normalized else item,
      ];
      state = state.copyWith(
        items: _sortAnnouncements(next),
        clearError: true,
      );
    }
    return null;
  }

  Future<String?> togglePin(AnnouncementEntity item) {
    return updateAnnouncement(item.copyWith(pinned: !item.pinned));
  }

  Future<String?> deleteAnnouncement(AnnouncementEntity item) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent) {
      return 'Only school staff can delete announcements.';
    }
    if (user.role == PortalRole.teacher && item.authorUid != user.uid) {
      return 'Teachers can only delete announcements they posted.';
    }

    if (isLive) {
      try {
        await _db!.collection('announcements').doc(item.id).delete();
      } catch (err) {
        return 'Failed to delete announcement: $err';
      }
    }

    if (mounted) {
      state = state.copyWith(
        items: state.items.where((a) => a.id != item.id).toList(),
        myAckedIds: Set<String>.from(state.myAckedIds)..remove(item.id),
        clearError: true,
      );
    }
    return null;
  }

  Future<String?> acknowledgeAnnouncement(AnnouncementEntity item) async {
    final user = _currentUser;
    if (user == null || user.uid.isEmpty) {
      return 'Sign in to acknowledge announcements.';
    }

    if (isLive) {
      try {
        await _db!
            .collection('announcements')
            .doc(item.id)
            .collection('acks')
            .doc(user.uid)
            .set({
          'uid': user.uid,
          'userName': _actorName,
          'userRole': _actorRoleKey,
          'acknowledgedAt': FieldValue.serverTimestamp(),
        });
      } catch (err) {
        return 'Could not record acknowledgement: $err';
      }
    }

    if (mounted) {
      state = state.copyWith(
        myAckedIds: Set<String>.from(state.myAckedIds)..add(item.id),
        clearError: true,
      );
    }
    return null;
  }

  Future<({List<AnnouncementAckEntity> acks, String? error})>
      loadAcksForAnnouncement(String announcementId) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent) {
      return (
        acks: const <AnnouncementAckEntity>[],
        error: 'Only staff can view acknowledgement lists.',
      );
    }
    if (!isLive) {
      return (acks: const <AnnouncementAckEntity>[], error: null);
    }

    try {
      final snap = await _db!
          .collection('announcements')
          .doc(announcementId)
          .collection('acks')
          .get();
      final acks = [
        for (final doc in snap.docs)
          AnnouncementAckEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => b.acknowledgedAt.compareTo(a.acknowledgedAt));
      return (acks: acks, error: null);
    } catch (err) {
      return (
        acks: const <AnnouncementAckEntity>[],
        error: 'Could not load acknowledgements: $err',
      );
    }
  }
}

final announcementProvider =
    StateNotifierProvider<AnnouncementRepository, AnnouncementState>((ref) {
  final ready = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final db = ready ? ref.watch(activeFirestoreProvider) : null;
  return AnnouncementRepository(
    db: db,
    currentUser: user,
    firebaseReady: ready,
  );
});
