import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

void downloadTextFile(
  String filename,
  String text, {
  String mime = 'text/csv;charset=utf-8',
}) {
  final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}

/// Opens the browser print dialog for a full HTML document (hidden iframe,
/// no pop-up blockers). "Save as PDF" there produces a vector PDF.
void printHtml(String html) {
  final blob = web.Blob([html.toJS].toJS, web.BlobPropertyBag(type: 'text/html'));
  final url = web.URL.createObjectURL(blob);
  final iframe = web.document.createElement('iframe') as web.HTMLIFrameElement
    ..style.cssText =
        'position:fixed;right:0;bottom:0;width:0;height:0;border:0;'
    ..src = url;
  iframe.onload = (web.Event _) {
    iframe.contentWindow?.print();
    Future<void>.delayed(const Duration(seconds: 60), () {
      iframe.remove();
      web.URL.revokeObjectURL(url);
    });
  }.toJS;
  web.document.body?.append(iframe);
}

/// Opens the browser file chooser for a .csv and returns its text
/// (null if nothing was chosen or reading failed).
Future<String?> pickTextFile() {
  final completer = Completer<String?>();
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = '.csv,.tsv,.txt,text/csv,text/tab-separated-values';
  input.onchange = (web.Event _) {
    final file = input.files?.item(0);
    if (file == null) {
      completer.complete(null);
      return;
    }
    file.text().toDart.then(
          (t) => completer.complete(t.toDart),
          onError: (Object _) => completer.complete(null),
        );
  }.toJS;
  input.click();
  return completer.future;
}

String? readLocal(String key) {
  try {
    return web.window.localStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

void writeLocal(String key, String value) {
  try {
    web.window.localStorage.setItem(key, value);
  } catch (_) {
    // storage unavailable
  }
}

/// Safely opens an external HTTPS URL (such as a pre-filled `https://wa.me/`
/// WhatsApp link) in a new tab with `noopener noreferrer`.
bool openExternalUrl(String url) {
  final trimmed = url.trim();
  if (!trimmed.startsWith('https://')) return false;
  try {
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = trimmed
      ..target = '_blank'
      ..rel = 'noopener noreferrer';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    return true;
  } catch (_) {
    return false;
  }
}

@JS('__scholaPwaCanPrompt')
external JSBoolean _scholaPwaCanPrompt();

@JS('__scholaPwaIsInstalled')
external JSBoolean _scholaPwaIsInstalled();

@JS('__scholaPwaIsIOS')
external JSBoolean _scholaPwaIsIOS();

@JS('__scholaPwaPromptInstall')
external JSPromise<JSBoolean> _scholaPwaPromptInstall();

bool pwaCanPrompt() {
  try {
    return _scholaPwaCanPrompt().toDart;
  } catch (_) {
    return false;
  }
}

bool pwaIsInstalled() {
  try {
    return _scholaPwaIsInstalled().toDart;
  } catch (_) {
    return false;
  }
}

bool pwaIsIOS() {
  try {
    return _scholaPwaIsIOS().toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> pwaPromptInstall() async {
  try {
    return (await _scholaPwaPromptInstall().toDart).toDart;
  } catch (_) {
    return false;
  }
}

void Function() subscribePwaChanges(void Function() onChanged) {
  try {
    final web.EventListener listener = (web.Event _) {
      onChanged();
    }.toJS;
    web.window.addEventListener('schola-pwa-changed', listener);
    return () {
      web.window.removeEventListener('schola-pwa-changed', listener);
    };
  } catch (_) {
    return () {};
  }
}
