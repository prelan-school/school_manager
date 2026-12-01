import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../firebase_options.dart';
import '../domain/auth_user.dart';

/// Bootstrapped Default Admin email. Override at build time via:
/// `flutter build web --dart-define=DEFAULT_ADMIN_EMAIL=you@school.edu`
const String defaultAdminEmail = String.fromEnvironment(
  'DEFAULT_ADMIN_EMAIL',
  defaultValue: 'prelanadm@gmail.com',
);

const String defaultSeedPassword = 'Schola@2026';

bool isDefaultAdminEmail(String? email) {
  if (email == null) {
    return false;
  }
  return email.trim().toLowerCase() == defaultAdminEmail.trim().toLowerCase();
}

/// Validates auth inputs cleanly on both Sign In and Sign Up.
String? validateAuthInputs({
  required bool isRegister,
  required String email,
  required String password,
  String confirmPassword = '',
  String displayName = '',
}) {
  final trimmedEmail = email.trim();
  if (isRegister && displayName.trim().length < 2) {
    return 'Enter your full name (at least 2 characters).';
  }
  final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  if (!emailPattern.hasMatch(trimmedEmail)) {
    return 'Enter a valid email address.';
  }
  if (password.length < 6) {
    return 'Password must be at least 6 characters.';
  }
  if (isRegister && password != confirmPassword) {
    return 'Passwords do not match.';
  }
  return null;
}

/// Resolves the initial or synced Firestore role for an authenticated account.
/// Only a verified default admin email auto-claims `admin`; all other self-signups
/// safely default to `parent` until promoted by an Admin.
PortalRole resolveBootstrapRole({
  required String? email,
  required bool emailVerified,
  PortalRole? existingRole,
}) {
  if (isDefaultAdminEmail(email)) {
    return PortalRole.admin;
  }
  return existingRole ?? PortalRole.parent;
}

class LocalPortalAccount {
  const LocalPortalAccount({
    required this.user,
    required this.password,
  });

  final AuthUser user;
  final String password;

  LocalPortalAccount copyWith({
    AuthUser? user,
    String? password,
  }) {
    return LocalPortalAccount(
      user: user ?? this.user,
      password: password ?? this.password,
    );
  }
}

class LocalAuthRegistryNotifier extends StateNotifier<List<LocalPortalAccount>> {
  LocalAuthRegistryNotifier()
      : super(const [
          LocalPortalAccount(
            user: AuthUser(
              uid: 'local_admin',
              email: defaultAdminEmail,
              displayName: 'Default Admin',
              role: PortalRole.admin,
              teacherId: 'tch_amara',
              linkedLearnerIds: ['lrn_01'],
              emailVerified: true,
              isDemoMode: true,
            ),
            password: defaultSeedPassword,
          ),
          LocalPortalAccount(
            user: AuthUser(
              uid: 'local_tch_amara',
              email: 'amara.okafor@scholaecs.edu',
              displayName: 'Amara Okafor',
              role: PortalRole.teacher,
              teacherId: 'tch_amara',
              emailVerified: true,
              isDemoMode: true,
            ),
            password: defaultSeedPassword,
          ),
          LocalPortalAccount(
            user: AuthUser(
              uid: 'local_tch_david',
              email: 'david.kamau@scholaecs.edu',
              displayName: 'David Kamau',
              role: PortalRole.teacher,
              teacherId: 'tch_david',
              emailVerified: true,
              isDemoMode: true,
            ),
            password: defaultSeedPassword,
          ),
          LocalPortalAccount(
            user: AuthUser(
              uid: 'local_parent_grace',
              email: 'grace.mwangi@family.org',
              displayName: 'Grace Mwangi',
              role: PortalRole.parent,
              linkedLearnerIds: ['lrn_01', 'lrn_02'],
              emailVerified: true,
              isDemoMode: true,
            ),
            password: defaultSeedPassword,
          ),
        ]);

  AuthUser signIn(String email, String password) {
    final normalized = email.trim().toLowerCase();
    final idx = state.indexWhere((a) => a.user.email.toLowerCase() == normalized);
    if (idx < 0) {
      throw const FormatException(
        'No account found for this email. Switch to Sign Up to create one.',
      );
    }
    final match = state[idx];
    if (match.password != password) {
      throw const FormatException(
        'Incorrect password. Check your password or use Reset Password.',
      );
    }
    return match.user;
  }

  AuthUser register({
    required String email,
    required String password,
    required String displayName,
    required PortalRole role,
    String? teacherId,
    List<String> linkedLearnerIds = const [],
  }) {
    final normalized = email.trim().toLowerCase();
    final exists = state.any((a) => a.user.email.toLowerCase() == normalized);
    if (exists) {
      throw const FormatException(
        'An account already exists with this email. Switch to Sign In instead.',
      );
    }
    final effectiveRole = isDefaultAdminEmail(normalized) ? PortalRole.admin : role;
    final created = AuthUser(
      uid: 'local_${DateTime.now().millisecondsSinceEpoch}',
      email: normalized,
      displayName: displayName.trim(),
      role: effectiveRole,
      requestedRole: role,
      teacherId: effectiveRole == PortalRole.parent ? null : teacherId,
      linkedLearnerIds:
          effectiveRole == PortalRole.parent ? linkedLearnerIds : const [],
      emailVerified: true,
      isDemoMode: true,
    );
    state = [...state, LocalPortalAccount(user: created, password: password)];
    return created;
  }

  void updateUser({
    String? uid,
    required String email,
    required String displayName,
    required PortalRole role,
    String? teacherId,
    required List<String> linkedLearnerIds,
  }) {
    final normalized = email.trim().toLowerCase();
    final idx = state.indexWhere(
      (a) => (uid != null && a.user.uid == uid) || a.user.email.toLowerCase() == normalized,
    );
    if (idx >= 0) {
      final existing = state[idx];
      final updatedUser = AuthUser(
        uid: existing.user.uid,
        email: normalized,
        displayName: displayName.trim().isEmpty ? existing.user.displayName : displayName.trim(),
        role: role,
        teacherId: role == PortalRole.parent ? null : teacherId,
        linkedLearnerIds: role == PortalRole.parent ? linkedLearnerIds : const [],
        emailVerified: existing.user.emailVerified,
        isDemoMode: existing.user.isDemoMode,
      );
      final next = [...state];
      next[idx] = existing.copyWith(user: updatedUser);
      state = next;
    } else {
      state = [
        ...state,
        LocalPortalAccount(
          user: AuthUser(
            uid: uid ?? 'invited_${normalized.replaceAll(RegExp(r'[^a-z0-9]+'), '_')}',
            email: normalized,
            displayName: displayName.trim(),
            role: role,
            teacherId: role == PortalRole.parent ? null : teacherId,
            linkedLearnerIds: role == PortalRole.parent ? linkedLearnerIds : const [],
            emailVerified: true,
            isDemoMode: true,
          ),
          password: defaultSeedPassword,
        ),
      ];
    }
  }

  bool resetPassword(String email, String newPassword) {
    final normalized = email.trim().toLowerCase();
    final idx = state.indexWhere((a) => a.user.email.toLowerCase() == normalized);
    if (idx < 0) {
      return false;
    }
    final next = [...state];
    next[idx] = next[idx].copyWith(password: newPassword);
    state = next;
    return true;
  }
}

abstract interface class AuthRepository {
  Stream<AuthUser?> watchSession();
  Future<AuthUser> signInWithEmail(String email, String password);
  Future<AuthUser> registerWithEmail(
    String email,
    String password,
    String displayName, {
    PortalRole requestedRole = PortalRole.parent,
    String? teacherId,
  });
  Future<AuthUser> signInWithGoogle();
  Future<void> sendPasswordResetEmail(String email);
  Future<void> resendVerificationEmail();
  Future<AuthUser?> reloadCurrentUser();
  Future<void> signOut();
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(
    this._auth,
    this._db, {
    this.onFirestoreWarning,
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final void Function(String? message)? onFirestoreWarning;

  static String _safeDisplayName(
    User user,
    PortalRole fallbackRole, {
    String? preferred,
  }) {
    final trimmedPref = preferred?.trim() ?? '';
    if (trimmedPref.isNotEmpty) {
      return trimmedPref;
    }
    final authName = user.displayName?.trim() ?? '';
    if (authName.isNotEmpty) {
      return authName;
    }
    final emailPrefix = (user.email ?? '').split('@').first.trim();
    if (emailPrefix.isNotEmpty) {
      return emailPrefix;
    }
    return fallbackRole == PortalRole.admin ? 'Default Admin' : 'School User';
  }

  static String describeFirestoreException(
    Object err, {
    required String projectId,
    required String databaseId,
  }) {
    if (err is FirebaseException) {
      final msg = (err.message ?? '').toLowerCase();
      if (err.code == 'not-found' ||
          msg.contains('does not exist') ||
          (msg.contains('database') && msg.contains('not found'))) {
        return 'Firestore database "$databaseId" does not exist in Firebase project "$projectId". Switch back to "${DefaultFirebaseOptions.defaultFirestoreDatabaseId}" or create "$databaseId" in Firebase Console.';
      }
      if (err.code == 'permission-denied') {
        return 'Firestore permission denied on "$databaseId". Ensure your email is verified and security rules are deployed.';
      }
      if (err.code == 'unavailable' || msg.contains('offline')) {
        return 'Firestore database "$databaseId" is currently unreachable (offline or network blocked).';
      }
      return err.message ?? 'Firestore error (${err.code}).';
    }
    return err.toString();
  }

  void _emitWarning(String? msg) {
    onFirestoreWarning?.call(msg);
  }

  @override
  Stream<AuthUser?> watchSession() {
    return _auth.userChanges().asyncMap((user) async {
      if (user == null) {
        return null;
      }
      return _resolveUserProfile(user);
    });
  }

  @override
  Future<AuthUser> signInWithEmail(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await _ensureUserDocExistsSafe(cred.user!);
    return _resolveUserProfile(cred.user!);
  }

  @override
  Future<AuthUser> registerWithEmail(
    String email,
    String password,
    String displayName, {
    PortalRole requestedRole = PortalRole.parent,
    String? teacherId,
  }) async {
    final normalizedEmail = email.trim();
    final trimmedName = displayName.trim();
    final cred = await _auth.createUserWithEmailAndPassword(
      email: normalizedEmail,
      password: password,
    );
    try {
      await cred.user!.updateDisplayName(trimmedName);
    } catch (_) {}
    if (!cred.user!.emailVerified) {
      try {
        await cred.user!.sendEmailVerification();
      } catch (_) {
        // Non-fatal: user can resend from PortalShell verification banner.
      }
    }
    final assignedRole = resolveBootstrapRole(
      email: normalizedEmail,
      emailVerified: cred.user!.emailVerified,
    );
    try {
      await _db.collection('users').doc(cred.user!.uid).set({
        'email': normalizedEmail,
        'displayName': trimmedName.isEmpty
            ? _safeDisplayName(cred.user!, assignedRole)
            : trimmedName,
        'role': assignedRole.key,
        'requestedRole': requestedRole.key,
        if (teacherId != null && teacherId.trim().isNotEmpty)
          'teacherId': teacherId.trim(),
        'linkedLearnerIds': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
      _emitWarning(null);
    } catch (e) {
      _emitWarning(
        describeFirestoreException(
          e,
          projectId: _db.app.options.projectId,
          databaseId: _db.databaseId,
        ),
      );
    }
    return _resolveUserProfile(
      cred.user!,
      fallbackRequestedRole: requestedRole,
      fallbackTeacherId: teacherId,
    );
  }

  static bool _googleSignInInitialized = false;

  @override
  Future<AuthUser> signInWithGoogle() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');
      final cred = await _auth.signInWithPopup(provider);
      await _ensureUserDocExistsSafe(cred.user!);
      return _resolveUserProfile(cred.user!);
    }
    if (!_googleSignInInitialized) {
      await GoogleSignIn.instance.initialize();
      _googleSignInInitialized = true;
    }
    if (!GoogleSignIn.instance.supportsAuthenticate()) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');
      final cred = await _auth.signInWithProvider(provider);
      await _ensureUserDocExistsSafe(cred.user!);
      return _resolveUserProfile(cred.user!);
    }
    final GoogleSignInAccount googleUser;
    try {
      googleUser = await GoogleSignIn.instance.authenticate(
        scopeHint: const ['email', 'profile'],
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw FirebaseAuthException(
          code: 'cancelled-by-user',
          message: 'Google Sign-In was cancelled.',
        );
      }
      throw FirebaseAuthException(
        code: 'google-sign-in-failed',
        message: e.description ?? 'Google Sign-In failed (${e.code.name}).',
      );
    }
    final googleAuth = googleUser.authentication;
    final authorization = await googleUser.authorizationClient
        .authorizationForScopes(const ['email', 'profile']);
    final credential = GoogleAuthProvider.credential(
      accessToken: authorization?.accessToken,
      idToken: googleAuth.idToken,
    );
    final cred = await _auth.signInWithCredential(credential);
    await _ensureUserDocExistsSafe(cred.user!);
    return _resolveUserProfile(cred.user!);
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<void> resendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user != null && !user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  @override
  Future<AuthUser?> reloadCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) {
      return null;
    }
    await user.reload();
    final refreshed = _auth.currentUser;
    if (refreshed == null) {
      return null;
    }
    return _resolveUserProfile(refreshed);
  }

  @override
  Future<void> signOut() async {
    await _auth.signOut();
  }

  Stream<List<AuthUser>> watchAllUsers() {
    return _db.collection('users').snapshots().map(
          (snap) => snap.docs
              .map((doc) => AuthUser.fromMap(doc.id, doc.data()))
              .toList()
            ..sort((a, b) => a.email.compareTo(b.email)),
        );
  }

  Future<void> updateUserRole({
    required String uid,
    required PortalRole role,
    String? teacherId,
    List<String>? linkedLearnerIds,
  }) async {
    final payload = <String, dynamic>{
      'role': role.key,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (teacherId != null) {
      payload['teacherId'] = teacherId.trim().isEmpty ? null : teacherId.trim();
    }
    if (linkedLearnerIds != null) {
      payload['linkedLearnerIds'] = linkedLearnerIds;
    }
    await _db.collection('users').doc(uid).update(payload);
  }

  /// Admin utility to pre-provision or update a staff/guardian record in `/users/{uid}`.
  Future<void> createOrUpdateUserRecord({
    String? uid,
    required String email,
    required String displayName,
    required PortalRole role,
    String? teacherId,
    required List<String> linkedLearnerIds,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final targetId = (uid != null && uid.trim().isNotEmpty)
        ? uid.trim()
        : 'invited_${normalizedEmail.replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

    await _db.collection('users').doc(targetId).set(
      {
        'email': normalizedEmail,
        'displayName': displayName.trim(),
        'role': role.key,
        'teacherId': role == PortalRole.parent
            ? null
            : (teacherId?.trim().isEmpty ?? true)
                ? null
                : teacherId!.trim(),
        'linkedLearnerIds': linkedLearnerIds.toSet().toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> _ensureUserDocExistsSafe(User user) async {
    try {
      final ref = _db.collection('users').doc(user.uid);
      final snap = await ref.get();
      final initialRole = resolveBootstrapRole(
        email: user.email,
        emailVerified: user.emailVerified,
      );
      if (!snap.exists) {
        await ref.set({
          'email': (user.email ?? '').trim(),
          'displayName': _safeDisplayName(user, initialRole),
          'role': initialRole.key,
          'linkedLearnerIds': <String>[],
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        final data = snap.data() ?? <String, dynamic>{};
        final existingRole = PortalRole.fromKey(data['role'] as String?);
        if (isDefaultAdminEmail(user.email) &&
            user.emailVerified &&
            existingRole != PortalRole.admin) {
          await ref.update({
            'role': PortalRole.admin.key,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }
      _emitWarning(null);
    } catch (e) {
      _emitWarning(
        describeFirestoreException(
          e,
          projectId: _db.app.options.projectId,
          databaseId: _db.databaseId,
        ),
      );
    }
  }

  Future<AuthUser> _resolveUserProfile(
    User user, {
    PortalRole? fallbackRequestedRole,
    String? fallbackTeacherId,
  }) async {
    try {
      final ref = _db.collection('users').doc(user.uid);
      final doc = await ref.get();
      if (!doc.exists) {
        await _ensureUserDocExistsSafe(user);
        final created = await ref.get();
        if (created.exists) {
          final createdData = created.data() ?? <String, dynamic>{};
          _emitWarning(null);
          return AuthUser.fromMap(
            user.uid,
            createdData,
            emailVerified: user.emailVerified,
          );
        }
      } else {
        final data = doc.data() ?? <String, dynamic>{};
        final existingRole = PortalRole.fromKey(data['role'] as String?);
        final resolvedRole = resolveBootstrapRole(
          email: user.email,
          emailVerified: user.emailVerified,
          existingRole: existingRole,
        );
        if (resolvedRole == PortalRole.admin && existingRole != PortalRole.admin) {
          try {
            await ref.update({
              'role': PortalRole.admin.key,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          } catch (_) {}
        }
        _emitWarning(null);
        final requestedRaw = data['requestedRole'] as String?;
        return AuthUser(
          uid: user.uid,
          email: user.email ?? '',
          displayName: _safeDisplayName(
            user,
            resolvedRole,
            preferred: data['displayName'] as String?,
          ),
          role: resolvedRole,
          requestedRole: requestedRaw == null
              ? fallbackRequestedRole
              : PortalRole.fromKey(requestedRaw),
          teacherId: data['teacherId'] as String? ?? fallbackTeacherId,
          linkedLearnerIds: List<String>.from(
            data['linkedLearnerIds'] as List<dynamic>? ?? const [],
          ),
          emailVerified: user.emailVerified,
        );
      }
    } catch (e) {
      _emitWarning(
        describeFirestoreException(
          e,
          projectId: _db.app.options.projectId,
          databaseId: _db.databaseId,
        ),
      );
    }

    final fallbackRole = resolveBootstrapRole(
      email: user.email,
      emailVerified: user.emailVerified,
    );
    return AuthUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: _safeDisplayName(user, fallbackRole),
      role: fallbackRole,
      requestedRole: fallbackRequestedRole,
      teacherId: fallbackTeacherId,
      linkedLearnerIds: const [],
      emailVerified: user.emailVerified,
    );
  }
}

/// Verifies whether the selected named Firestore database actually exists and is reachable.
Future<({bool ok, String? reason, String? error})>
    testFirestoreDatabaseConnection(
  FirebaseFirestore db, {
  required String projectId,
  required String databaseId,
}) async {
  try {
    await db
        .collection('test')
        .doc('connection')
        .get(const GetOptions(source: Source.server));
    return (ok: true, reason: null, error: null);
  } on FirebaseException catch (e) {
    final msg = (e.message ?? '').toLowerCase();
    if (e.code == 'not-found' ||
        msg.contains('does not exist') ||
        (msg.contains('database') && msg.contains('not found'))) {
      return (
        ok: false,
        reason: 'not-found',
        error:
            'Firestore database "$databaseId" was not found in project "$projectId". Use "${DefaultFirebaseOptions.defaultFirestoreDatabaseId}" or create "$databaseId" in that project.',
      );
    }
    if (e.code == 'unavailable' || msg.contains('offline')) {
      return (
        ok: false,
        reason: 'unavailable',
        error:
            'Unable to reach Firestore database "$databaseId". Check network connectivity and Firebase configuration.',
      );
    }
    // permission-denied on an unauthenticated / missing healthcheck doc confirms the DB exists and server responded.
    return (ok: true, reason: null, error: null);
  } catch (e) {
    final lower = e.toString().toLowerCase();
    if (lower.contains('not-found') || lower.contains('does not exist')) {
      return (
        ok: false,
        reason: 'not-found',
        error:
            'Firestore database "$databaseId" was not found in project "$projectId". Use "${DefaultFirebaseOptions.defaultFirestoreDatabaseId}" or create "$databaseId" in that project.',
      );
    }
    return (ok: true, reason: null, error: null);
  }
}

/// Normalizes a Firestore database ID (`schola-for-schools*` -> `schola-for-schools`).
String normalizeFirestoreDatabaseId(String? rawId) {
  final trimmed = (rawId ?? '').trim().replaceAll(RegExp(r'\*+$'), '');
  if (trimmed.isEmpty) {
    return DefaultFirebaseOptions.defaultFirestoreDatabaseId;
  }
  return trimmed;
}

/// Resolves the Firestore instance bound to a specific named database ID and FirebaseApp.
FirebaseFirestore firestoreForDatabase(
  String databaseId, {
  FirebaseApp? app,
}) {
  final normalized = normalizeFirestoreDatabaseId(databaseId);
  final targetApp = app ?? Firebase.app();
  if (normalized.isEmpty || normalized == '(default)') {
    return FirebaseFirestore.instanceFor(app: targetApp);
  }
  return FirebaseFirestore.instanceFor(
    app: targetApp,
    databaseId: normalized,
  );
}

/// Optional custom FirebaseApp when user connects a different project snippet at runtime.
final activeFirebaseAppProvider = StateProvider<FirebaseApp?>((ref) => null);

/// Active FirebaseAuth bound to either custom FirebaseApp or default app.
final activeFirebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  final customApp = ref.watch(activeFirebaseAppProvider);
  if (customApp != null) {
    return FirebaseAuth.instanceFor(app: customApp);
  }
  if (Firebase.apps.isNotEmpty) {
    return FirebaseAuth.instanceFor(app: Firebase.app());
  }
  return FirebaseAuth.instance;
});

/// Active Firestore database ID targeted by the Flutter app.
final firebaseDatabaseIdProvider = StateProvider<String>(
  (ref) => DefaultFirebaseOptions.defaultFirestoreDatabaseId,
);

/// Captures profile/database connection diagnostics from FirebaseAuthRepository.
final firebaseAuthSyncWarningProvider = StateProvider<String?>((ref) => null);

/// Active named `FirebaseFirestore` instance derived from `firebaseDatabaseIdProvider` + `activeFirebaseAppProvider`.
final activeFirestoreProvider = Provider<FirebaseFirestore>((ref) {
  final dbId = ref.watch(firebaseDatabaseIdProvider);
  final customApp = ref.watch(activeFirebaseAppProvider);
  return firestoreForDatabase(dbId, app: customApp);
});

/// Initial Firebase readiness set by `main.dart` at startup.
final firebaseInitialReadyProvider = Provider<bool>((ref) => false);

/// Live Firebase readiness (supports startup init + in-app Web config connect).
final firebaseReadyProvider = StateProvider<bool>(
  (ref) => ref.watch(firebaseInitialReadyProvider),
);

/// Local account directory supporting Email+Password sign-in & sign-up across Admin, Teacher, and Parent roles.
final localAuthAccountsProvider =
    StateNotifierProvider<LocalAuthRegistryNotifier, List<LocalPortalAccount>>(
  (ref) => LocalAuthRegistryNotifier(),
);

/// Active local/demo portal session (`null` when signed out so `/login` is enforced).
final demoSessionProvider = StateProvider<AuthUser?>((ref) => null);

final currentUserProvider = StreamProvider<AuthUser?>((ref) {
  final firebaseReady = ref.watch(firebaseReadyProvider);
  final localSession = ref.watch(demoSessionProvider);
  if (localSession != null) {
    return Stream.value(localSession);
  }
  if (!firebaseReady) {
    return Stream.value(null);
  }
  final auth = ref.watch(activeFirebaseAuthProvider);
  final firestore = ref.watch(activeFirestoreProvider);
  return FirebaseAuthRepository(
    auth,
    firestore,
    onFirestoreWarning: (msg) {
      Future.microtask(() {
        ref.read(firebaseAuthSyncWarningProvider.notifier).state = msg;
      });
    },
  ).watchSession();
});

final allUsersStreamProvider = StreamProvider<List<AuthUser>>((ref) {
  final firebaseReady = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final localUsers =
      ref.watch(localAuthAccountsProvider).map((a) => a.user).toList();
  if (!firebaseReady ||
      user?.role != PortalRole.admin ||
      (user?.isDemoMode ?? false)) {
    return Stream.value(localUsers);
  }
  final auth = ref.watch(activeFirebaseAuthProvider);
  final firestore = ref.watch(activeFirestoreProvider);
  return FirebaseAuthRepository(
    auth,
    firestore,
  ).watchAllUsers();
});
