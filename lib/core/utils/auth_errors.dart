import 'package:firebase_auth/firebase_auth.dart';

/// Turns a Firebase email/password error into a message an admin can act on.
String describeAuthEmailError(Object err) {
  if (err is FirebaseAuthException) {
    const hints = <String, String>{
      'operation-not-allowed':
          'Email/Password sign-in is disabled in Firebase Console → Authentication → Sign-in method.',
      'too-many-requests':
          'Firebase is rate-limiting emails for this address/project. Wait a few minutes and resend.',
      'invalid-email': 'The email address is not valid.',
      'user-not-found': 'No Firebase login exists for this email yet.',
      'network-request-failed': 'Network error while contacting Firebase.',
      'unauthorized-continue-uri':
          'This site is not in Firebase Console → Authentication → Settings → Authorized domains.',
      'quota-exceeded': 'The Firebase email quota for this project has been reached.',
    };
    final hint = hints[err.code];
    return 'auth/${err.code} — ${hint ?? (err.message ?? 'Email could not be sent.')}';
  }
  return err.toString();
}
