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

bool pwaCanPrompt() => false;

bool pwaIsInstalled() => false;

bool pwaIsIOS() => false;

Future<bool> pwaPromptInstall() async => false;

void Function() subscribePwaChanges(void Function() onChanged) => () {};
