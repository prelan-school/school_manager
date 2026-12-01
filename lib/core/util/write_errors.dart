import 'package:material_ui/material_ui.dart';
import '../firebase/write_failure.dart';

/// Lets non-widget code (the data layer, error handlers) show a message to
/// the person using the app.
final GlobalKey<ScaffoldMessengerState> rootMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

String? _lastMessage;
DateTime _lastShown = DateTime.fromMillisecondsSinceEpoch(0);

/// Shows [message] as a red banner. The same message is not repeated within a
/// few seconds.
void showProblem(String message) {
  final now = DateTime.now();
  if (message == _lastMessage && now.difference(_lastShown).inSeconds < 4) {
    return;
  }
  _lastMessage = message;
  _lastShown = now;
  final messenger = rootMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFFB91C1C),
        duration: const Duration(seconds: 9),
        showCloseIcon: true,
        behavior: SnackBarBehavior.floating,
        content: Text(message),
      ),
    );
}

/// For `PlatformDispatcher.onError`: shows a friendly message for a rejected
/// save that nobody caught. Returns true when it handled the error.
bool handleUncaughtError(Object error, StackTrace stack) {
  if (!isFirestoreFailure(error)) return false;
  showProblem(WriteFailure.from(error).message);
  return true;
}
