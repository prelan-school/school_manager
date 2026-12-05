/// RFC-4180-style CSV parsing plus forgiving header matching (same rules as
/// the web app).
List<List<String>> parseCsv(String text) {
  final src = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (inQuotes) {
      if (ch == '"' && i + 1 < src.length && src[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (ch == '"') {
        inQuotes = false;
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      endCell();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < src.length && src[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(ch);
    }
  }
  endRow();
  return rows;
}

String normalizeHeader(String h) =>
    h.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

class CsvRecords {
  const CsvRecords(this.records, this.missing, this.rowNumbers);
  final List<Map<String, String>> records;
  final List<String> missing;
  final List<int> rowNumbers;
}

/// Maps rows to records keyed by canonical field names using alias lists.
CsvRecords toRecords(List<List<String>> rows, Map<String, List<String>> aliases) {
  if (rows.isEmpty) return CsvRecords(const [], aliases.keys.toList(), const []);
  final header = rows.first.map(normalizeHeader).toList();
  final columnFor = <String, int>{};
  aliases.forEach((field, names) {
    final idx = header.indexWhere(names.contains);
    if (idx >= 0) columnFor[field] = idx;
  });
  final missing = aliases.keys.where((f) => !columnFor.containsKey(f)).toList();
  final records = <Map<String, String>>[];
  final numbers = <int>[];
  for (var i = 1; i < rows.length; i++) {
    final rec = <String, String>{};
    columnFor.forEach((field, idx) {
      rec[field] = idx < rows[i].length ? rows[i][idx].trim() : '';
    });
    records.add(rec);
    numbers.add(i + 1);
  }
  return CsvRecords(records, missing, numbers);
}

bool isRealIsoDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final d = DateTime.tryParse(value);
  return d != null && d.toIso8601String().substring(0, 10) == value;
}

int? parseScore(String value) {
  final n = num.tryParse(value.replaceAll('%', '').trim());
  if (value.trim().isEmpty || n == null || n < 0 || n > 100) return null;
  return n.round();
}

/// CBE bands: EE 75–100, ME 50–74, AE 25–49, BE 0–24. Returns the mastery key.
String masteryKeyFromScore(int score) {
  if (score >= 75) return 'exceeding';
  if (score >= 50) return 'meeting';
  if (score >= 25) return 'approaching';
  return 'developing';
}

String? parseMasteryKey(String value) {
  const map = {
    'exceeding': 'exceeding', 'ee': 'exceeding',
    'meeting': 'meeting', 'me': 'meeting',
    'approaching': 'approaching', 'ae': 'approaching',
    'developing': 'developing', 'be': 'developing',
  };
  return map[value.trim().toLowerCase()];
}
