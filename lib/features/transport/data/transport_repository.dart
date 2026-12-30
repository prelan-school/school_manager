import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../core/ecs/school_entity.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/transport_models.dart';

class TransportState {
  const TransportState({
    this.routes = const [],
    this.boardingLogsById = const {},
    this.pickupContacts = const [],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<BusRouteEntity> routes;
  final Map<String, BusBoardingLogEntity> boardingLogsById;
  final List<PickupContactEntity> pickupContacts;
  final bool loading;
  final bool loaded;
  final String? error;

  TransportState copyWith({
    List<BusRouteEntity>? routes,
    Map<String, BusBoardingLogEntity>? boardingLogsById,
    List<PickupContactEntity>? pickupContacts,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return TransportState(
      routes: routes ?? this.routes,
      boardingLogsById: boardingLogsById ?? this.boardingLogsById,
      pickupContacts: pickupContacts ?? this.pickupContacts,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class TransportRepository extends StateNotifier<TransportState> {
  TransportRepository({
    required FirebaseFirestore? db,
    required AuthUser? currentUser,
    required bool firebaseReady,
  })  : _db = db,
        _currentUser = currentUser,
        _firebaseReady = firebaseReady,
        super(const TransportState());

  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final bool _firebaseReady;

  bool get isLive => _firebaseReady && _db != null;

  String get _actorName {
    final clean = _currentUser?.displayName.trim() ?? '';
    return clean.isNotEmpty ? clean : 'Staff';
  }

  Future<void> loadStaffTransport({bool forceRefresh = false}) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent) return;
    if (!forceRefresh && state.loaded) return;
    if (!isLive) {
      state = state.copyWith(loading: false, loaded: true, clearError: true);
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final res = await Future.wait([
        _db!.collection('bus_routes').get(),
        _db.collection('pickup_contacts').get(),
      ]);
      final routes = [
        for (final doc in res[0].docs)
          BusRouteEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => a.name.compareTo(b.name));
      final contacts = [
        for (final doc in res[1].docs)
          PickupContactEntity.fromMap(doc.id, doc.data()),
      ]..sort((a, b) => a.learnerName.compareTo(b.learnerName));

      if (!mounted) return;
      state = state.copyWith(
        routes: routes,
        pickupContacts: contacts,
        loading: false,
        loaded: true,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load transport data: $err',
      );
    }
  }

  Future<void> loadBoardingLog({
    required String date,
    required BusRouteEntity route,
  }) async {
    final user = _currentUser;
    if (user == null || user.role == PortalRole.parent || !isLive) return;
    final logId = BusBoardingLogEntity.buildId(date, route.id);
    try {
      final doc = await _db!.collection('bus_boarding_logs').doc(logId).get();
      if (!mounted || !doc.exists || doc.data() == null) return;
      final next = Map<String, BusBoardingLogEntity>.from(state.boardingLogsById);
      next[logId] = BusBoardingLogEntity.fromMap(doc.id, doc.data()!);
      state = state.copyWith(boardingLogsById: next);
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(error: 'Could not load boarding log: $err');
    }
  }

  Future<String?> saveRoute(BusRouteEntity route) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can manage bus routes.';
    }
    final cleanId = route.id.trim().isNotEmpty
        ? route.id.trim()
        : (isLive
            ? _db!.collection('bus_routes').doc().id
            : 'rt_${DateTime.now().microsecondsSinceEpoch}');
    final normalized = BusRouteEntity(
      id: cleanId,
      name: route.name.trim(),
      vehiclePlate: route.vehiclePlate.trim().toUpperCase(),
      driverName: route.driverName.trim(),
      driverPhone: route.driverPhone.trim(),
      matronName: route.matronName?.trim(),
      matronPhone: route.matronPhone?.trim(),
      stops: route.stops,
      locationId: route.locationId,
      active: route.active,
      updatedAt: DateTime.now(),
    );

    if (isLive) {
      try {
        await _db!
            .collection('bus_routes')
            .doc(cleanId)
            .set(normalized.toFirestoreWriteMap());
      } catch (err) {
        return 'Failed to save bus route: $err';
      }
    }

    if (mounted) {
      final next = [
        for (final r in state.routes)
          if (r.id != cleanId) r,
        normalized,
      ]..sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(routes: next, clearError: true);
    }
    return null;
  }

  Future<String?> deleteRoute(String routeId) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can delete bus routes.';
    }
    if (isLive) {
      try {
        await _db!.collection('bus_routes').doc(routeId).delete();
      } catch (err) {
        return 'Failed to delete bus route: $err';
      }
    }
    if (mounted) {
      state = state.copyWith(
        routes: state.routes.where((r) => r.id != routeId).toList(),
        clearError: true,
      );
    }
    return null;
  }

  Future<String?> setBoardingStatus({
    required String date,
    required BusRouteEntity route,
    required String learnerId,
    required bool isMorning,
    required BoardingStatus? status,
  }) async {
    if (_currentUser == null || _currentUser.role == PortalRole.parent) {
      return 'Only staff can update boarding logs.';
    }
    final logId = BusBoardingLogEntity.buildId(date, route.id);
    final existing = state.boardingLogsById[logId] ??
        BusBoardingLogEntity(
          id: logId,
          date: date,
          routeId: route.id,
          routeName: route.name,
          morning: const {},
          evening: const {},
          updatedBy: _actorName,
        );
    final nextMorning = Map<String, String>.from(existing.morning);
    final nextEvening = Map<String, String>.from(existing.evening);
    final target = isMorning ? nextMorning : nextEvening;
    if (status == null) {
      target.remove(learnerId);
    } else {
      target[learnerId] = status.key;
    }

    final updated = BusBoardingLogEntity(
      id: logId,
      date: date,
      routeId: route.id,
      routeName: route.name,
      morning: nextMorning,
      evening: nextEvening,
      updatedBy: _actorName,
      updatedAt: DateTime.now(),
    );

    if (isLive) {
      try {
        await _db!
            .collection('bus_boarding_logs')
            .doc(logId)
            .set(updated.toFirestoreWriteMap(actorName: _actorName));
      } catch (err) {
        return 'Failed to save boarding status: $err';
      }
    }

    if (mounted) {
      final map = Map<String, BusBoardingLogEntity>.from(state.boardingLogsById);
      map[logId] = updated;
      state = state.copyWith(boardingLogsById: map, clearError: true);
    }
    return null;
  }

  Future<String?> savePickupContact(PickupContactEntity contact) async {
    if (_currentUser == null || _currentUser.role == PortalRole.parent) {
      return 'Only staff can save authorized pickup contacts.';
    }
    final cleanId = contact.id.trim().isNotEmpty
        ? contact.id.trim()
        : (isLive
            ? _db!.collection('pickup_contacts').doc().id
            : 'pk_${DateTime.now().microsecondsSinceEpoch}');
    final normalized = PickupContactEntity(
      id: cleanId,
      learnerId: contact.learnerId.trim(),
      learnerName: contact.learnerName.trim(),
      fullName: contact.fullName.trim(),
      relationship: contact.relationship.trim(),
      phone: contact.phone.trim(),
      idNote: contact.idNote?.trim(),
      active: contact.active,
      updatedBy: _actorName,
      updatedAt: DateTime.now(),
    );

    if (isLive) {
      try {
        await _db!
            .collection('pickup_contacts')
            .doc(cleanId)
            .set(normalized.toFirestoreWriteMap(actorName: _actorName));
      } catch (err) {
        return 'Failed to save pickup contact: $err';
      }
    }

    if (mounted) {
      final next = [
        for (final c in state.pickupContacts)
          if (c.id != cleanId) c,
        normalized,
      ]..sort((a, b) => a.learnerName.compareTo(b.learnerName));
      state = state.copyWith(pickupContacts: next, clearError: true);
    }
    return null;
  }

  Future<String?> deletePickupContact(String contactId) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can delete pickup contacts.';
    }
    if (isLive) {
      try {
        await _db!.collection('pickup_contacts').doc(contactId).delete();
      } catch (err) {
        return 'Failed to delete pickup contact: $err';
      }
    }
    if (mounted) {
      state = state.copyWith(
        pickupContacts:
            state.pickupContacts.where((c) => c.id != contactId).toList(),
        clearError: true,
      );
    }
    return null;
  }
}

final transportProvider =
    StateNotifierProvider<TransportRepository, TransportState>((ref) {
  final ready = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final db = ready ? ref.watch(activeFirestoreProvider) : null;
  return TransportRepository(
    db: db,
    currentUser: user,
    firebaseReady: ready,
  );
});
