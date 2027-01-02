/// Detects whether a pasted or uploaded spreadsheet uses comma (CSV),
/// tab (TSV / Excel copy-paste), or semicolon (regional Excel CSV).
String detectSpreadsheetDelimiter(String src) {
  var inQuotes = false;
  var commas = 0;
  var tabs = 0;
  var semis = 0;
  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (inQuotes) {
      if (ch == '"' && i + 1 < src.length && src[i + 1] == '"') {
        i++;
      } else if (ch == '"') {
        inQuotes = false;
      }
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == '\n' || ch == '\r') {
      if (commas > 0 || tabs > 0 || semis > 0) break;
    } else if (ch == ',') {
      commas++;
    } else if (ch == '\t') {
      tabs++;
    } else if (ch == ';') {
      semis++;
    }
  }
  if (tabs > 0 && tabs >= commas) return '\t';
  if (commas == 0 && semis > 0) return ';';
  return ',';
}

/// RFC-4180-style CSV/TSV parsing plus forgiving delimiter detection for
/// Excel CSV uploads and copy-pasted spreadsheet ranges.
List<List<String>> parseCsv(String text, {String? delimiter}) {
  final src = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final sep = delimiter ?? detectSpreadsheetDelimiter(src);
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
    } else if (ch == sep) {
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

/// Splits multi-item spreadsheet cells separated by ';', '|', or newlines.
List<String> splitMultiValueCell(String raw) {
  if (raw.trim().isEmpty) return const [];
  return raw
      .split(RegExp(r'[;|\n]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

/// Splits catalog code/tag cells separated by ',', ';', '|', or newlines.
List<String> splitCodeListCell(String raw) {
  if (raw.trim().isEmpty) return const [];
  return raw
      .split(RegExp(r'[,;|\n]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

class CsvRecords {
  const CsvRecords(this.records, this.missing, this.rowNumbers);
  final List<Map<String, String>> records;
  final List<String> missing;
  final List<int> rowNumbers;
}

/// Maps rows to records keyed by canonical field names using alias lists.
/// Aliases are checked in priority order so exact canonical column names
/// always win over looser fallback headers when both appear in a sheet.
CsvRecords toRecords(List<List<String>> rows, Map<String, List<String>> aliases) {
  if (rows.isEmpty) return CsvRecords(const [], aliases.keys.toList(), const []);
  final header = rows.first.map(normalizeHeader).toList();
  final columnFor = <String, int>{};
  final usedIndices = <int>{};
  aliases.forEach((field, names) {
    for (final alias in names) {
      for (var i = 0; i < header.length; i++) {
        if (!usedIndices.contains(i) && header[i] == alias) {
          columnFor[field] = i;
          usedIndices.add(i);
          break;
        }
      }
      if (columnFor.containsKey(field)) break;
    }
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

/// Returns original header labels that did not match any known alias,
/// so spreadsheet importers can warn users instead of silently dropping data.
List<String> findUnrecognizedHeaders(
  List<List<String>> rows,
  Map<String, List<String>> aliases,
) {
  if (rows.isEmpty) return const [];
  final known = <String>{
    for (final list in aliases.values) ...list,
  };
  final unknown = <String>[];
  for (final raw in rows.first) {
    final trimmed = raw.replaceAll(RegExp(r'[\u00A0\s]+'), ' ').trim();
    if (trimmed.isEmpty) continue;
    final norm = normalizeHeader(trimmed);
    if (norm.isNotEmpty && !known.contains(norm)) {
      unknown.add(trimmed);
    }
  }
  return unknown;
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

/// CBE bands: EE 75-100, ME 50-74, AE 25-49, BE 0-24. Returns the mastery key.
String masteryKeyFromScore(int score) {
  if (score >= 75) return 'exceeding';
  if (score >= 50) return 'meeting';
  if (score >= 25) return 'approaching';
  return 'developing';
}

String? parseMasteryKey(String value) {
  const map = {
    'exceeding': 'exceeding',
    'ee': 'exceeding',
    'meeting': 'meeting',
    'me': 'meeting',
    'approaching': 'approaching',
    'ae': 'approaching',
    'developing': 'developing',
    'be': 'developing',
  };
  return map[value.trim().toLowerCase()];
}

String escapeSpreadsheetCell(String value, {String delimiter = ','}) {
  final clean = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final needsQuotes = clean.contains(delimiter) ||
      clean.contains('"') ||
      clean.contains('\n') ||
      clean.startsWith(' ') ||
      clean.endsWith(' ');
  if (!needsQuotes) return clean;
  return '"${clean.replaceAll('"', '""')}"';
}

String formatSpreadsheet(
  List<List<String>> rows, {
  String delimiter = ',',
}) {
  if (rows.isEmpty) return '';
  final buf = StringBuffer();
  for (final row in rows) {
    buf.write(
      row
          .map((cell) => escapeSpreadsheetCell(cell, delimiter: delimiter))
          .join(delimiter),
    );
    buf.write('\r\n');
  }
  return buf.toString();
}

String convertCsvToTsv(String csvText) {
  final rows = parseCsv(csvText);
  return formatSpreadsheet(rows, delimiter: '\t');
}

