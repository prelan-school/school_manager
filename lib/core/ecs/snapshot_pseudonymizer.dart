/// Replaces learner (and optional staff) names inside nested snapshot payloads
/// with stable aliases such as "Learner-001" / "Staff-001" before data leaves
/// the device, and restores real names in the AI response for display.
class SnapshotPseudonymizer {
  SnapshotPseudonymizer(
    Iterable<String> learnerNames, {
    Iterable<String> staffNames = const [],
  }) {
    final aliasPairs = <(String realName, String alias)>[];

    final uniqueLearners = learnerNames
        .map((n) => n.trim())
        .where((n) => n.length > 1)
        .toSet()
        .toList()
      ..sort();
    for (var i = 0; i < uniqueLearners.length; i++) {
      final alias = 'Learner-${(i + 1).toString().padLeft(3, '0')}';
      aliasPairs.add((uniqueLearners[i], alias));
      _aliasByName[uniqueLearners[i]] = alias;
      _nameByAlias[alias] = uniqueLearners[i];
    }

    final uniqueStaff = staffNames
        .map((n) => n.trim())
        .where((n) => n.length > 1 && !_aliasByName.containsKey(n))
        .toSet()
        .toList()
      ..sort();
    for (var i = 0; i < uniqueStaff.length; i++) {
      final alias = 'Staff-${(i + 1).toString().padLeft(3, '0')}';
      aliasPairs.add((uniqueStaff[i], alias));
      _aliasByName[uniqueStaff[i]] = alias;
      _nameByAlias[alias] = uniqueStaff[i];
    }

    // Match longest names first so multi-word names win over single-token matches.
    aliasPairs.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    if (aliasPairs.isNotEmpty) {
      _toAlias = RegExp(
        '(?<![\\p{L}\\p{N}])(${aliasPairs.map((e) => RegExp.escape(e.$1)).join('|')})(?![\\p{L}\\p{N}])',
        unicode: true,
      );
    }
  }

  final Map<String, String> _aliasByName = {};
  final Map<String, String> _nameByAlias = {};
  RegExp? _toAlias;
  static final RegExp _aliasPattern = RegExp(r'(?:Learner|Staff)-\d{3}');

  dynamic pseudonymize(dynamic value) {
    final re = _toAlias;
    if (re == null) return value;
    return _walk(
      value,
      (s) => s.replaceAllMapped(re, (m) => _aliasByName[m[0]!] ?? m[0]!),
    );
  }

  dynamic restore(dynamic value) => _walk(
        value,
        (s) => s.replaceAllMapped(
          _aliasPattern,
          (m) => _nameByAlias[m[0]!] ?? m[0]!,
        ),
      );

  dynamic _walk(dynamic value, String Function(String) fn) {
    if (value is String) return fn(value);
    if (value is List) return value.map((v) => _walk(v, fn)).toList();
    if (value is Map) {
      return value.map((k, v) => MapEntry(k, _walk(v, fn)));
    }
    return value;
  }
}
