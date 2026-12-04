/// Replaces learner names (including inside free text) with stable aliases such
/// as "Learner-001" before data leaves the device, and maps aliases in the AI
/// response back to real names for display.
class SnapshotPseudonymizer {
  SnapshotPseudonymizer(Iterable<String> learnerNames) {
    final names = learnerNames
        .map((n) => n.trim())
        .where((n) => n.length > 1)
        .toSet()
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length)); // longest first
    for (var i = 0; i < names.length; i++) {
      final alias = 'Learner-${(i + 1).toString().padLeft(3, '0')}';
      _aliasByName[names[i]] = alias;
      _nameByAlias[alias] = names[i];
    }
    if (names.isNotEmpty) {
      _toAlias = RegExp(
        '(?<![\\p{L}\\p{N}])(${names.map(RegExp.escape).join('|')})(?![\\p{L}\\p{N}])',
        unicode: true,
      );
    }
  }

  final Map<String, String> _aliasByName = {};
  final Map<String, String> _nameByAlias = {};
  RegExp? _toAlias;
  static final RegExp _aliasPattern = RegExp(r'Learner-\d{3}');

  dynamic pseudonymize(dynamic value) {
    final re = _toAlias;
    if (re == null) return value;
    return _walk(value, (s) => s.replaceAllMapped(re, (m) => _aliasByName[m[0]!] ?? m[0]!));
  }

  dynamic restore(dynamic value) => _walk(
        value,
        (s) => s.replaceAllMapped(_aliasPattern, (m) => _nameByAlias[m[0]!] ?? m[0]!),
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
