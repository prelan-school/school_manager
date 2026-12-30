import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../../../firebase_options.dart';

const String phoneEmailDomain = 'phone.school.invalid';
const String _functionsRegion = 'us-central1';

/// Normalizes a Kenyan or E.164 phone number to digits-only international format
/// matching `normalizeKenyaWhatsAppNumber` in Cloud Functions.
///
/// Examples:
/// - `0712 401 218` -> `254712401218`
/// - `0110 123 456` -> `254110123456`
/// - `712401218`    -> `254712401218`
/// - `+254712401218` -> `254712401218`
String? normalizeKenyaPhoneDigits(String raw) {
  var cleaned = raw.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  if (cleaned.isEmpty) return null;

  if (cleaned.startsWith('+')) {
    cleaned = cleaned.substring(1);
  } else if (cleaned.startsWith('00')) {
    cleaned = cleaned.substring(2);
  }

  if (!RegExp(r'^\d+$').hasMatch(cleaned)) {
    return null;
  }

  // Local Kenyan mobile format: 07XXXXXXXX or 01XXXXXXXX
  if (cleaned.length == 10 &&
      (cleaned.startsWith('07') || cleaned.startsWith('01'))) {
    return '254${cleaned.substring(1)}';
  }

  // Short Kenyan mobile format without leading 0: 7XXXXXXXX or 1XXXXXXXX
  if (cleaned.length == 9 &&
      (cleaned.startsWith('7') || cleaned.startsWith('1'))) {
    return '254$cleaned';
  }

  // Full Kenyan international format: 254XXXXXXXXX
  if (cleaned.length == 12 && cleaned.startsWith('254')) {
    return cleaned;
  }

  // Other valid E.164 international numbers (10-15 digits)
  if (cleaned.length >= 10 &&
      cleaned.length <= 15 &&
      !cleaned.startsWith('0')) {
    return cleaned;
  }

  return null;
}

String phoneToE164(String digits) => '+$digits';

String phoneToSyntheticEmail(String digits) => '$digits@$phoneEmailDomain';

String phoneToInviteDocId(String digits) => 'phone_$digits';

bool isSyntheticPhoneEmail(String? email) {
  if (email == null) return false;
  return email.trim().toLowerCase().endsWith('@$phoneEmailDomain');
}

/// Calls `completePhonePasswordAuth` with the freshly SMS-verified Firebase
/// Phone Auth ID token to activate an invited phone account or reset its
/// password, then replaces the temporary phone session with a normal
/// Email/Password session (so daily sign-ins require zero SMS messages).
Future<({String status, String email, String phoneNumber})>
    completePhonePasswordAuth({
  required FirebaseAuth auth,
  required String password,
}) async {
  final currentUser = auth.currentUser;
  if (currentUser == null) {
    throw StateError('Phone verification session expired. Request a new SMS code.');
  }

  String? idToken;
  try {
    idToken = await currentUser.getIdToken(true);
  } catch (_) {
    await auth.signOut().catchError((_) {});
    rethrow;
  }

  if (idToken == null || idToken.trim().isEmpty) {
    await auth.signOut().catchError((_) {});
    throw StateError('Could not verify your SMS session token.');
  }

  final projectId = auth.app.options.projectId.trim().isNotEmpty
      ? auth.app.options.projectId.trim()
      : DefaultFirebaseOptions.currentPlatform.projectId;

  final uri = Uri.https(
    '$_functionsRegion-$projectId.cloudfunctions.net',
    '/completePhonePasswordAuth',
  );

  Map<String, dynamic> decoded = const {};
  int statusCode = 0;
  try {
    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'password': password}),
        )
        .timeout(const Duration(seconds: 25));

    statusCode = response.statusCode;
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    } catch (_) {
      decoded = const {};
    }
  } catch (_) {
    await auth.signOut().catchError((_) {});
    rethrow;
  }

  if (statusCode < 200 || statusCode >= 300) {
    await auth.signOut().catchError((_) {});
    final msg = (decoded['error'] as String?)?.trim();
    throw StateError(
      (msg != null && msg.isNotEmpty)
          ? msg
          : 'Phone account setup failed (HTTP $statusCode).',
    );
  }

  final syntheticEmail = (decoded['email'] as String?)?.trim().toLowerCase() ?? '';
  final phoneNumber = (decoded['phoneNumber'] as String?)?.trim() ?? '';
  final status = (decoded['status'] as String?)?.trim() ?? 'activated';

  if (syntheticEmail.isEmpty) {
    await auth.signOut().catchError((_) {});
    throw StateError('Server did not return a valid account identifier.');
  }

  // Always clear the temporary phone-only session before signing into the
  // permanent password-backed account.
  await auth.signOut().catchError((_) {});
  await auth.signInWithEmailAndPassword(
    email: syntheticEmail,
    password: password,
  );

  return (
    status: status,
    email: syntheticEmail,
    phoneNumber: phoneNumber,
  );
}
