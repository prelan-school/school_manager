// Non-web fallback (unit tests, other platforms).
final Map<String, String> _memory = {};

void downloadTextFile(
  String filename,
  String text, {
  String mime = 'text/csv;charset=utf-8',
}) {}

void printHtml(String html) {}

Future<String?> pickTextFile() async => null;

String? readLocal(String key) => _memory[key];

void writeLocal(String key, String value) {
  _memory[key] = value;
}

bool openExternalUrl(String url) => false;
