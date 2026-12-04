/// Converts the app's simple report Markdown (#/##/### headings, "- " bullets,
/// **bold**, plain paragraphs) into a print-ready HTML document. The browser's
/// "Save as PDF" in the print dialog then yields a vector PDF.
String markdownToPrintableHtml(String markdown, {String title = 'Report'}) {
  String esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  String inline(String s) => esc(s).replaceAllMapped(
        RegExp(r'\*\*(.+?)\*\*'),
        (m) => '<strong>${m[1]}</strong>',
      );

  final out = StringBuffer();
  var inList = false;
  void closeList() {
    if (inList) {
      out.writeln('</ul>');
      inList = false;
    }
  }

  for (final raw in markdown.split(RegExp(r'\r?\n'))) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      closeList();
      continue;
    }
    final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
    if (heading != null) {
      closeList();
      final level = heading[1]!.length;
      out.writeln('<h$level>${inline(heading[2]!)}</h$level>');
    } else if (line.startsWith('- ')) {
      if (!inList) {
        out.writeln('<ul>');
        inList = true;
      }
      out.writeln('<li>${inline(line.substring(2))}</li>');
    } else {
      closeList();
      out.writeln('<p>${inline(line)}</p>');
    }
  }
  closeList();

  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>${esc(title)}</title>
<style>
  body{font-family:Arial,Helvetica,sans-serif;color:#0f172a;margin:32px;line-height:1.45}
  h1{font-size:22px;border-bottom:2px solid #1d4ed8;padding-bottom:6px}
  h2{font-size:16px;margin-top:22px;color:#1d4ed8}
  h3{font-size:13px;margin-top:14px}
  p,li{font-size:12px} ul{padding-left:18px}
  @media print{body{margin:12mm}}
</style></head><body>
$out
</body></html>''';
}
