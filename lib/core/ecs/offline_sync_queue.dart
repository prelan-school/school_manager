import 'dart:convert';

import '../platform/web_io.dart';

class OfflineWriteOp {
  const OfflineWriteOp({
    required this.id,
    required this.collectionPath,
    required this.docId,
    required this.payload,
    this.yearRootCollection,
    this.yearId,
    this.merge = false,
    required this.label,
    required this.queuedAt,
  });

  final String id;
  final String collectionPath;
  final String docId;
  final Map<String, dynamic> payload;
  final String? yearRootCollection;
  final String? yearId;
  final bool merge;
  final String label;
  final String queuedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'collectionPath': collectionPath,
        'docId': docId,
        'payload': payload,
        if (yearRootCollection != null)
          'yearRootCollection': yearRootCollection,
        if (yearId != null) 'yearId': yearId,
        'merge': merge,
        'label': label,
        'queuedAt': queuedAt,
      };

  static OfflineWriteOp? fromJson(Map<String, dynamic> map) {
    final id = (map['id'] as String?)?.trim() ?? '';
    final col = (map['collectionPath'] as String?)?.trim() ?? '';
    final docId = (map['docId'] as String?)?.trim() ?? '';
    final rawPayload = map['payload'];
    if (id.isEmpty || col.isEmpty || docId.isEmpty || rawPayload is! Map) {
      return null;
    }
    return OfflineWriteOp(
      id: id,
      collectionPath: col,
      docId: docId,
      payload: Map<String, dynamic>.from(rawPayload),
      yearRootCollection: map['yearRootCollection'] as String?,
      yearId: map['yearId'] as String?,
      merge: map['merge'] as bool? ?? false,
      label: (map['label'] as String?) ?? col,
      queuedAt: (map['queuedAt'] as String?) ?? '',
    );
  }
}

/// Persistent browser-local write queue for daily school operations (attendance,
/// assessments, diary entries) when Firestore connectivity drops temporarily.
class OfflineWriteQueueStore {
  OfflineWriteQueueStore({required String userKey})
      : _storageKey = 'schola_ecs_offline_queue_v1_$userKey' {
    _load();
  }

  final String _storageKey;
  final List<OfflineWriteOp> _ops = [];

  int get length => _ops.length;
  bool get isEmpty => _ops.isEmpty;
  bool get isNotEmpty => _ops.isNotEmpty;
  List<OfflineWriteOp> get items => List.unmodifiable(_ops);

  void _load() {
    _ops.clear();
    final raw = readLocal(_storageKey);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final item in decoded) {
        if (item is Map) {
          final parsed =
              OfflineWriteOp.fromJson(Map<String, dynamic>.from(item));
          if (parsed != null) {
            _ops.add(parsed);
          }
        }
      }
    } catch (_) {
      // Ignore corrupt localStorage payload cleanly.
    }
  }

  void _persist() {
    try {
      if (_ops.isEmpty) {
        writeLocal(_storageKey, '[]');
        return;
      }
      writeLocal(
        _storageKey,
        jsonEncode(_ops.map((op) => op.toJson()).toList()),
      );
    } catch (_) {
      // Ignore storage quota / privacy-mode errors.
    }
  }

  void enqueueAll(List<OfflineWriteOp> incoming) {
    if (incoming.isEmpty) return;
    final indexByKey = <String, int>{
      for (var i = 0; i < _ops.length; i++)
        '${_ops[i].collectionPath}::${_ops[i].docId}': i,
    };
    for (final op in incoming) {
      final key = '${op.collectionPath}::${op.docId}';
      final existingIdx = indexByKey[key];
      if (existingIdx != null) {
        _ops[existingIdx] = op;
      } else {
        indexByKey[key] = _ops.length;
        _ops.add(op);
      }
    }
    _persist();
  }

  void removeIds(Set<String> ids) {
    if (ids.isEmpty || _ops.isEmpty) return;
    _ops.removeWhere((op) => ids.contains(op.id));
    _persist();
  }
}
