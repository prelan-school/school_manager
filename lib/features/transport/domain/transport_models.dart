import 'package:cloud_firestore/cloud_firestore.dart';

class BusRouteEntity {
  const BusRouteEntity({
    required this.id,
    required this.name,
    required this.vehiclePlate,
    required this.driverName,
    required this.driverPhone,
    required this.stops,
    required this.active,
    this.matronName,
    this.matronPhone,
    this.locationId,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String vehiclePlate;
  final String driverName;
  final String driverPhone;
  final String? matronName;
  final String? matronPhone;
  final List<String> stops;
  final String? locationId;
  final bool active;
  final DateTime? updatedAt;

  BusRouteEntity copyWith({
    String? name,
    String? vehiclePlate,
    String? driverName,
    String? driverPhone,
    String? matronName,
    String? matronPhone,
    List<String>? stops,
    String? locationId,
    bool clearLocationId = false,
    bool? active,
  }) {
    return BusRouteEntity(
      id: id,
      name: name ?? this.name,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      driverName: driverName ?? this.driverName,
      driverPhone: driverPhone ?? this.driverPhone,
      matronName: matronName ?? this.matronName,
      matronPhone: matronPhone ?? this.matronPhone,
      stops: stops ?? this.stops,
      locationId: clearLocationId ? null : (locationId ?? this.locationId),
      active: active ?? this.active,
      updatedAt: updatedAt,
    );
  }

  factory BusRouteEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    final rawStops = map['stops'] as List<dynamic>? ?? const [];
    return BusRouteEntity(
      id: id,
      name: (map['name'] as String? ?? 'Route').trim(),
      vehiclePlate: (map['vehiclePlate'] as String? ?? '').trim(),
      driverName: (map['driverName'] as String? ?? '').trim(),
      driverPhone: (map['driverPhone'] as String? ?? '').trim(),
      matronName: (map['matronName'] as String?)?.trim(),
      matronPhone: (map['matronPhone'] as String?)?.trim(),
      stops: [
        for (final s in rawStops)
          if (s.toString().trim().isNotEmpty) s.toString().trim(),
      ],
      locationId: (map['locationId'] as String?)?.trim(),
      active: map['active'] as bool? ?? true,
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap() {
    final map = <String, dynamic>{
      'name': name.trim(),
      'vehiclePlate': vehiclePlate.trim().toUpperCase(),
      'driverName': driverName.trim(),
      'driverPhone': driverPhone.trim(),
      'stops': [
        for (final s in stops)
          if (s.trim().isNotEmpty) s.trim(),
      ],
      'active': active,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (matronName != null && matronName!.trim().isNotEmpty) {
      map['matronName'] = matronName!.trim();
    }
    if (matronPhone != null && matronPhone!.trim().isNotEmpty) {
      map['matronPhone'] = matronPhone!.trim();
    }
    if (locationId != null && locationId!.trim().isNotEmpty) {
      map['locationId'] = locationId!.trim();
    }
    return map;
  }
}

enum BoardingStatus {
  boarded('boarded', 'Boarded'),
  dropped('dropped', 'Dropped'),
  absent('absent', 'Absent');

  const BoardingStatus(this.key, this.label);
  final String key;
  final String label;

  static BoardingStatus? fromKey(String? raw) {
    if (raw == null) return null;
    for (final s in BoardingStatus.values) {
      if (s.key == raw) return s;
    }
    return null;
  }
}

class BusBoardingLogEntity {
  const BusBoardingLogEntity({
    required this.id,
    required this.date,
    required this.routeId,
    required this.routeName,
    required this.morning,
    required this.evening,
    required this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String date; // YYYY-MM-DD
  final String routeId;
  final String routeName;
  final Map<String, String> morning; // learnerId -> BoardingStatus.key
  final Map<String, String> evening; // learnerId -> BoardingStatus.key
  final String updatedBy;
  final DateTime? updatedAt;

  static String buildId(String date, String routeId) {
    final cleanDate = date.trim().substring(0, date.trim().length >= 10 ? 10 : date.trim().length);
    final cleanRoute = routeId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${cleanDate}_$cleanRoute';
  }

  factory BusBoardingLogEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    Map<String, String> parseMap(dynamic raw) {
      if (raw is! Map) return {};
      return {
        for (final entry in raw.entries)
          entry.key.toString(): entry.value.toString(),
      };
    }

    return BusBoardingLogEntity(
      id: id,
      date: (map['date'] as String? ?? '').trim(),
      routeId: (map['routeId'] as String? ?? '').trim(),
      routeName: (map['routeName'] as String? ?? 'Route').trim(),
      morning: parseMap(map['morning']),
      evening: parseMap(map['evening']),
      updatedBy: (map['updatedBy'] as String? ?? 'Staff').trim(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap({required String actorName}) => {
        'date': date.trim(),
        'routeId': routeId.trim(),
        'routeName': routeName.trim().isNotEmpty ? routeName.trim() : 'Route',
        'morning': morning,
        'evening': evening,
        'updatedBy': actorName.trim().isNotEmpty ? actorName.trim() : 'Staff',
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

class PickupContactEntity {
  const PickupContactEntity({
    required this.id,
    required this.learnerId,
    required this.learnerName,
    required this.fullName,
    required this.relationship,
    required this.phone,
    required this.active,
    required this.updatedBy,
    this.idNote,
    this.updatedAt,
  });

  final String id;
  final String learnerId;
  final String learnerName;
  final String fullName;
  final String relationship;
  final String phone;
  final String? idNote;
  final bool active;
  final String updatedBy;
  final DateTime? updatedAt;

  factory PickupContactEntity.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return PickupContactEntity(
      id: id,
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? 'Learner').trim(),
      fullName: (map['fullName'] as String? ?? '').trim(),
      relationship: (map['relationship'] as String? ?? 'Guardian').trim(),
      phone: (map['phone'] as String? ?? '').trim(),
      idNote: (map['idNote'] as String?)?.trim(),
      active: map['active'] as bool? ?? true,
      updatedBy: (map['updatedBy'] as String? ?? 'Staff').trim(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap({required String actorName}) {
    final map = <String, dynamic>{
      'learnerId': learnerId.trim(),
      'learnerName':
          learnerName.trim().isNotEmpty ? learnerName.trim() : 'Learner',
      'fullName': fullName.trim(),
      'relationship':
          relationship.trim().isNotEmpty ? relationship.trim() : 'Guardian',
      'phone': phone.trim(),
      'active': active,
      'updatedBy': actorName.trim().isNotEmpty ? actorName.trim() : 'Staff',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (idNote != null && idNote!.trim().isNotEmpty) {
      map['idNote'] = idNote!.trim();
    }
    return map;
  }
}
