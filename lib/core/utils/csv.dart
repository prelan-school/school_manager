/// Minimal CSV serializer. Cells beginning with = + - @ (or tab/CR) are
/// prefixed with an apostrophe so spreadsheets never evaluate them as formulas.
class CsvColumn<T> {
  const CsvColumn(this.header, this.value);
  final String header;
  final Object? Function(T row) value;
}

final RegExp _formulaStart = RegExp(r'^[=+\-@\t\r]');
final RegExp _plainNumber = RegExp(r'^-?\d+(\.\d+)?$');

String _escapeCell(Object? raw) {
  var text = raw == null ? '' : raw.toString();
  if (_formulaStart.hasMatch(text) && !_plainNumber.hasMatch(text)) {
    text = "'$text";
  }
  if (text.contains(RegExp(r'[",\n\r]'))) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

String toCsv<T>(List<T> rows, List<CsvColumn<T>> columns) {
  final head = columns.map((c) => _escapeCell(c.header)).join(',');
  final body = rows.map(
    (row) => columns.map((c) => _escapeCell(c.value(row))).join(','),
  );
  // Leading BOM so Excel opens UTF-8 correctly.
  return '\uFEFF${[head, ...body].join('\r\n')}\r\n';
}
