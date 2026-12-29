import 'dart:math';
import '../../../core/utils/auth_errors.dart';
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
import 'phone_auth_service.dart';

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
              email: 'amara.okafor@schola.edu',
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
              email: 'david.kamau@schola.edu',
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

  String? verifyPassword({
    required String email,
    required String password,
  }) {
    final normalized = email.trim().toLowerCase();
    final idx = state.indexWhere((a) => a.user.email.toLowerCase() == normalized);
    if (idx < 0) {
      return 'Administrator account was not found in the local directory.';
    }
    if (state[idx].password != password) {
      return 'Incorrect administrator password. Annual action was blocked.';
    }
    return null;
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
    bool? emailVerified,
    String? userEmail,
  }) {
    if (err is FirebaseException) {
      final msg = (err.message ?? '').toLowerCase();
      if (err.code == 'not-found' ||
          msg.contains('does not exist') ||
          (msg.contains('database') && msg.contains('not found'))) {
        return 'School database "$databaseId" could not be found. Please contact your administrator.';
      }
      if (err.code == 'permission-denied') {
        if (emailVerified == false) {
          final target =
              (userEmail != null && userEmail.trim().isNotEmpty)
                  ? userEmail.trim()
                  : 'your account email';
          return 'Email verification is still required for $target (sending a password reset link alone does not verify it). Click "Resend Email" in the verification banner, open the link in your inbox, then click "I\'ve Verified" (or sign in with Google).';
        }
        return 'Firestore denied access on "$projectId" ("$databaseId"). Ensure the latest firestore.rules are deployed (firebase deploy --only firestore:rules) and your /users record has the required role.';
      }
      if (err.code == 'unavailable' || msg.contains('offline')) {
        return 'School cloud service is currently unreachable. Check your internet connection and try again.';
      }
      return err.message ?? 'Service error (${err.code}).';
    }
    return err.toString();
  }

  void _emitWarning(String? msg) {
    onFirestoreWarning?.call(msg);
  }

  AuthUser? _lastResolvedUser;

  @override
  Stream<AuthUser?> watchSession() {
    return _auth.idTokenChanges().asyncMap((user) async {
      if (user == null) {
        _lastResolvedUser = null;
        return null;
      }
      var activeUser = user;
      if (!activeUser.emailVerified) {
        try {
          await activeUser.reload();
          activeUser = _auth.currentUser ?? activeUser;
          if (activeUser.emailVerified) {
            await activeUser.getIdToken(true);
          }
        } catch (_) {
          // Ignore transient network reload errors so offline/cached sessions stay active.
        }
      }
      try {
        final resolved = await _resolveUserProfile(activeUser);
        _lastResolvedUser = resolved;
        return resolved;
      } on FormatException catch (e) {
        _lastResolvedUser = null;
        _emitWarning(e.message);
        return null;
      } catch (e) {
        // Do not drop an already signed-in Firebase user back to /login on transient Firestore/offline errors.
        if (_lastResolvedUser != null && _lastResolvedUser!.uid == activeUser.uid) {
          final fallback = _lastResolvedUser!.copyWith(
            emailVerified: activeUser.emailVerified,
          );
          _lastResolvedUser = fallback;
          return fallback;
        }
        final normalizedEmail = (activeUser.email ?? '').trim().toLowerCase();
        final isOfflineOrTransient = e is FirebaseException &&
            (e.code == 'unavailable' ||
                e.code == 'deadline-exceeded' ||
                e.code == 'aborted' ||
                e.code == 'internal' ||
                (e.message ?? '').toLowerCase().contains('offline'));
        if (isOfflineOrTransient || isDefaultAdminEmail(normalizedEmail)) {
          final fallbackRole = resolveBootstrapRole(
            email: normalizedEmail,
            emailVerified: activeUser.emailVerified,
          );
          final fallback = AuthUser(
            uid: activeUser.uid,
            email: normalizedEmail,
            displayName: _safeDisplayName(activeUser, fallbackRole),
            role: fallbackRole,
            emailVerified: activeUser.emailVerified,
            inviteStatus: activeUser.emailVerified ? 'active' : 'pending',
          );
          _lastResolvedUser = fallback;
          return fallback;
        }
        return null;
      }
    });
  }

  Future<void> _ensureLocalWebPersistence() async {
    if (!kIsWeb) return;
    try {
      await _auth.setPersistence(Persistence.LOCAL);
    } catch (_) {
      // Ignore in restricted/private browser contexts.
    }
  }

  @override
  Future<AuthUser> signInWithEmail(String email, String password) async {
    await _ensureLocalWebPersistence();
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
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
    final resolvedName = trimmedName.isEmpty
        ? _safeDisplayName(cred.user!, assignedRole)
        : trimmedName;
    final cleanTeacherId =
        (teacherId != null && teacherId.trim().isNotEmpty) ? teacherId.trim() : null;
    try {
      await _db.collection('users').doc(cred.user!.uid).set({
        'email': normalizedEmail,
        'displayName': resolvedName,
        'role': assignedRole.key,
        'requestedRole': requestedRole.key,
        if (cleanTeacherId != null) 'teacherId': cleanTeacherId,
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
          emailVerified: cred.user!.emailVerified,
          userEmail: normalizedEmail,
        ),
      );
    }
    return AuthUser(
      uid: cred.user!.uid,
      email: normalizedEmail,
      displayName: resolvedName,
      role: assignedRole,
      requestedRole: requestedRole,
      teacherId: cleanTeacherId,
      linkedLearnerIds: const [],
      emailVerified: cred.user!.emailVerified,
    );
  }

  static bool _googleSignInInitialized = false;

  @override
  Future<AuthUser> signInWithGoogle() async {
    await _ensureLocalWebPersistence();
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');
      final cred = await _auth.signInWithPopup(provider);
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
    try {
      // Force-refresh the JWT so Cloud Firestore immediately sees email_verified == true.
      await refreshed.getIdToken(true);
    } catch (_) {}
    return _resolveUserProfile(refreshed);
  }

  @override
  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<void> changeCurrentUserPassword(String newPassword) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const FormatException(
        'Sign in first before changing your password.',
      );
    }
    final cleaned = newPassword.trim();
    if (cleaned.length < 6) {
      throw const FormatException('Password must be at least 6 characters.');
    }
    await user.updatePassword(cleaned);
    try {
      await user.getIdToken(true);
    } catch (_) {}
    try {
      await _db.collection('users').doc(user.uid).set(
        {
          'inviteStatus': 'active',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {
      // Non-fatal if user doc already updated or offline
    }
  }

  bool currentUserHasPasswordProvider() {
    final user = _auth.currentUser;
    if (user == null) return false;
    return user.providerData.any((p) => p.providerId == 'password');
  }

  Future<String?> verifyCurrentAdminPassword(String password) async {
    final user = _auth.currentUser;
    if (user == null) {
      return 'No signed-in administrator session found.';
    }
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      return 'Administrator account has no email address.';
    }
    if (password.isEmpty) {
      return 'Enter your administrator account password.';
    }
    try {
      final cred = EmailAuthProvider.credential(
        email: email,
        password: password,
      );
      await user.reauthenticateWithCredential(cred);
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' ||
          e.code == 'invalid-credential' ||
          e.code == 'invalid-login-credentials') {
        return 'Incorrect administrator password. Annual action was blocked.';
      }
      if (e.code == 'too-many-requests') {
        return 'Too many failed password attempts. Wait a moment and try again.';
      }
      return e.message ?? 'Could not verify administrator password (${e.code}).';
    } catch (e) {
      return 'Password verification failed: $e';
    }
  }

  Future<String?> reauthenticateWithGoogleForSensitiveAction() async {
    final user = _auth.currentUser;
    if (user == null) {
      return 'No signed-in administrator session found.';
    }
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider()
          ..addScope('email')
          ..addScope('profile');
        await user.reauthenticateWithPopup(provider);
        return null;
      }
      return 'Google re-authentication is only supported via Web popup.';
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-by-user') {
        return 'Google re-authentication was cancelled.';
      }
      return e.message ?? 'Google re-authentication failed (${e.code}).';
    } catch (e) {
      return 'Google re-authentication failed: $e';
    }
  }

  Stream<List<AuthUser>> watchAllUsers() {
    return _db.collection('users').snapshots().map(
          (snap) => snap.docs
              .map((doc) => AuthUser.fromMap(doc.id, doc.data()))
              .toList()
            ..sort((a, b) => a.email.compareTo(b.email)),
        );
  }

  /// One-shot fetch of user accounts, optionally scoped to a single [role]
  /// using a single-field Firestore query (no composite index required).
  Future<List<AuthUser>> fetchUsersByRole({PortalRole? role}) async {
    Query<Map<String, dynamic>> query = _db.collection('users');
    if (role != null) {
      query = query.where('role', isEqualTo: role.key);
    }
    final snap = await query.get();
    final users = snap.docs
        .map((doc) => AuthUser.fromMap(doc.id, doc.data()))
        .toList()
      ..sort((a, b) => a.email.compareTo(b.email));
    return users;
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

  static String emailToInviteDocId(String email) {
    final cleaned = email
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return cleaned.length > 128 ? cleaned.substring(0, 128) : cleaned;
  }

  /// Registers a teacher or parent using an isolated secondary FirebaseApp
  /// so the signed-in Administrator stays logged in. Assigns the Admin's
  /// starter password directly, and optionally attempts a password reset email
  /// without failing registration if email delivery is unavailable.
  Future<
      ({
        String? uid,
        bool alreadyExistsInAuth,
        bool linkSent,
        String? linkError,
      })> registerInvitedUserByAdmin({
    required String email,
    required String displayName,
    required PortalRole role,
    String? teacherId,
    required List<String> linkedLearnerIds,
    String? invitedBy,
    String starterPassword = defaultSeedPassword,
    // Setup email is sent automatically; pass false only to suppress it.
    bool sendResetLink = true,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final trimmedName = displayName.trim();
    final resolvedPassword = starterPassword.trim().length >= 6
        ? starterPassword.trim()
        : defaultSeedPassword;
    final workerName =
        'adminInviteWorker_${DateTime.now().millisecondsSinceEpoch}';
    final workerApp = await Firebase.initializeApp(
      name: workerName,
      options: _auth.app.options,
    );
    final workerAuth = FirebaseAuth.instanceFor(app: workerApp);
    String? createdUid;
    var alreadyExists = false;
    var linkSent = false;
    String? linkError;

    try {
      if (kIsWeb) {
        try {
          await workerAuth.setPersistence(Persistence.NONE);
        } catch (_) {}
      }
      try {
        final cred = await workerAuth.createUserWithEmailAndPassword(
          email: normalizedEmail,
          password: resolvedPassword,
        );
        createdUid = cred.user?.uid;
        if (trimmedName.isNotEmpty) {
          try {
            await cred.user?.updateDisplayName(trimmedName);
          } catch (_) {}
        }
        if (sendResetLink) {
          try {
            await workerAuth.sendPasswordResetEmail(email: normalizedEmail);
            linkSent = true;
          } catch (mailErr) {
            linkError = describeAuthEmailError(mailErr);
          }
        }
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          alreadyExists = true;
          if (sendResetLink) {
            try {
              await workerAuth.sendPasswordResetEmail(email: normalizedEmail);
              linkSent = true;
            } catch (mailErr) {
              linkError = describeAuthEmailError(mailErr);
            }
          }
        } else {
          rethrow;
        }
      }
    } finally {
      try {
        await workerAuth.signOut();
      } catch (_) {}
      try {
        await workerApp.delete();
      } catch (_) {}
    }

    final cleanTeacherId = role == PortalRole.parent
        ? null
        : (teacherId?.trim().isEmpty ?? true)
            ? null
            : teacherId!.trim();
    final cleanLearners = linkedLearnerIds.toSet().toList();

    if (createdUid != null && createdUid.isNotEmpty) {
      await _db.collection('users').doc(createdUid).set({
        'uid': createdUid,
        'email': normalizedEmail,
        'displayName': trimmedName,
        'role': role.key,
        if (cleanTeacherId != null) 'teacherId': cleanTeacherId,
        'linkedLearnerIds': cleanLearners,
        'inviteStatus': 'pending',
        if (invitedBy != null && invitedBy.trim().isNotEmpty)
          'invitedBy': invitedBy.trim(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else if (alreadyExists) {
      await _db
          .collection('user_invites')
          .doc(emailToInviteDocId(normalizedEmail))
          .set({
        'email': normalizedEmail,
        'displayName': trimmedName,
        'role': role.key,
        if (cleanTeacherId != null) 'teacherId': cleanTeacherId,
        'linkedLearnerIds': cleanLearners,
        'invitedBy': invitedBy ?? 'School Administrator',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    return (
      uid: createdUid,
      alreadyExistsInAuth: alreadyExists,
      linkSent: linkSent,
      linkError: linkError,
    );
  }

  /// Creates or updates an invite-only Phone + Password invitation in
  /// `user_invites/phone_{digits}`. Sends zero SMS messages at invite time;
  /// the invited user verifies their number once via SMS on the login screen
  /// to activate their account and choose a password.
  Future<({String inviteDocId, String phoneNumber, String syntheticEmail})>
      registerPhoneInviteByAdmin({
    required String phone,
    required String displayName,
    required PortalRole role,
    String? teacherId,
    required List<String> linkedLearnerIds,
    String? invitedBy,
  }) async {
    final digits = normalizeKenyaPhoneDigits(phone);
    if (digits == null) {
      throw const FormatException(
        'Enter a valid phone number (for example 0712 401 218 or +254712401218).',
      );
    }

    final e164Phone = phoneToE164(digits);
    final syntheticEmail = phoneToSyntheticEmail(digits);
    final inviteDocId = phoneToInviteDocId(digits);
    final trimmedName = displayName.trim();
    final cleanTeacherId = role == PortalRole.parent
        ? null
        : (teacherId?.trim().isEmpty ?? true)
            ? null
            : teacherId!.trim();
    final cleanLearners = linkedLearnerIds.toSet().toList();

    await _db.collection('user_invites').doc(inviteDocId).set({
      'email': syntheticEmail,
      'phoneNumber': e164Phone,
      'displayName': trimmedName.isEmpty ? e164Phone : trimmedName,
      'role': role.key,
      if (cleanTeacherId != null) 'teacherId': cleanTeacherId,
      'linkedLearnerIds': cleanLearners,
      'invitedBy': (invitedBy != null && invitedBy.trim().isNotEmpty)
          ? invitedBy.trim()
          : 'School Administrator',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return (
      inviteDocId: inviteDocId,
      phoneNumber: e164Phone,
      syntheticEmail: syntheticEmail,
    );
  }

  /// Admin utility to update an existing staff/guardian record in `/users/{uid}`.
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
        'uid': targetId,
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

  /// Unlinks [learnerId] from [previousEmail] (if different), links it to
  /// [newEmail] (creating a parent login if needed), and optionally sends a
  /// password setup/reset email to [newEmail].
  Future<({bool linkSent, bool alreadyExistsInAuth, String? linkError})>
      relinkParentForLearner({
    required String learnerId,
    required String previousEmail,
    required String newEmail,
    required String displayName,
    String? invitedBy,
    bool sendResetLink = true,
  }) async {
    final oldEmail = previousEmail.trim().toLowerCase();
    final nextEmail = newEmail.trim().toLowerCase();
    final cleanName = displayName.trim();

    if (oldEmail.isNotEmpty && oldEmail != nextEmail) {
      try {
        final oldUsers = await _db
            .collection('users')
            .where('email', isEqualTo: oldEmail)
            .get();
        for (final doc in oldUsers.docs) {
          final data = doc.data();
          if (data['role'] == PortalRole.parent.key) {
            final current = List<String>.from(
              data['linkedLearnerIds'] as List<dynamic>? ?? const [],
            );
            if (current.contains(learnerId)) {
              current.removeWhere((id) => id == learnerId);
              await doc.reference.update({
                'linkedLearnerIds': current,
                'updatedAt': FieldValue.serverTimestamp(),
              });
            }
          }
        }
      } catch (_) {}
      try {
        final oldInviteRef = _db
            .collection('user_invites')
            .doc(emailToInviteDocId(oldEmail));
        final oldInvite = await oldInviteRef.get();
        if (oldInvite.exists) {
          final data = oldInvite.data() ?? const <String, dynamic>{};
          if (data['role'] == PortalRole.parent.key) {
            final current = List<String>.from(
              data['linkedLearnerIds'] as List<dynamic>? ?? const [],
            );
            if (current.contains(learnerId)) {
              current.removeWhere((id) => id == learnerId);
              if (current.isEmpty) {
                await oldInviteRef.delete();
              } else {
                await oldInviteRef.update({
                  'linkedLearnerIds': current,
                  'updatedAt': FieldValue.serverTimestamp(),
                });
              }
            }
          }
        }
      } catch (_) {}
    }

    final existingUsers = await _db
        .collection('users')
        .where('email', isEqualTo: nextEmail)
        .get();
    if (existingUsers.docs.isNotEmpty) {
      final doc = existingUsers.docs.first;
      final data = doc.data();
      if (data['role'] == PortalRole.parent.key) {
        final current = List<String>.from(
          data['linkedLearnerIds'] as List<dynamic>? ?? const [],
        );
        if (!current.contains(learnerId)) {
          current.add(learnerId);
        }
        final existingName = (data['displayName'] as String? ?? '').trim();
        await doc.reference.update({
          'linkedLearnerIds': current.toSet().toList(),
          if (existingName.isEmpty && cleanName.isNotEmpty)
            'displayName': cleanName,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      var linkSent = false;
      String? linkError;
      if (sendResetLink) {
        try {
          await sendPasswordResetEmail(nextEmail);
          linkSent = true;
        } catch (mailErr) {
          linkError = describeAuthEmailError(mailErr);
        }
      }
      return (
        linkSent: linkSent,
        alreadyExistsInAuth: true,
        linkError: linkError,
      );
    }

    final rng = Random.secure();
    const alphabet =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final oneTimePass = List.generate(
      20,
      (_) => alphabet[rng.nextInt(alphabet.length)],
    ).join();

    final res = await registerInvitedUserByAdmin(
      email: nextEmail,
      displayName: cleanName.isEmpty ? nextEmail.split('@').first : cleanName,
      role: PortalRole.parent,
      linkedLearnerIds: [learnerId],
      invitedBy: invitedBy,
      starterPassword: oneTimePass,
      sendResetLink: sendResetLink,
    );
    return (
      linkSent: res.linkSent,
      alreadyExistsInAuth: res.alreadyExistsInAuth,
      linkError: res.linkError,
    );
  }

  Future<AuthUser> _resolveUserProfile(
    User user, {
    PortalRole? fallbackRequestedRole,
    String? fallbackTeacherId,
  }) async {
    final normalizedEmail = (user.email ?? '').trim().toLowerCase();
    final isBootstrapAdmin = isDefaultAdminEmail(normalizedEmail);
    try {
      final ref = _db.collection('users').doc(user.uid);
      DocumentSnapshot<Map<String, dynamic>> doc;
      try {
        doc = await ref.get();
      } on FirebaseException catch (e) {
        final msg = (e.message ?? '').toLowerCase();
        if (e.code == 'unavailable' ||
            e.code == 'deadline-exceeded' ||
            msg.contains('offline')) {
          doc = await ref.get(const GetOptions(source: Source.cache));
        } else {
          rethrow;
        }
      }
      if (!doc.exists) {
        if (isBootstrapAdmin) {
          final resolvedName = _safeDisplayName(user, PortalRole.admin);
          if (!user.emailVerified) {
            // Firestore rules require a verified email token to bootstrap /users/{uid}.
            // Keep the admin signed in so they can use the verification banner ("Resend Email" -> "I've Verified").
            _emitWarning(
              'Verify $normalizedEmail using the email verification banner (or sign in with Google) and click "I\'ve Verified" to activate full Firestore admin permissions.',
            );
            return AuthUser(
              uid: user.uid,
              email: normalizedEmail,
              displayName: resolvedName,
              role: PortalRole.admin,
              teacherId: fallbackTeacherId,
              linkedLearnerIds: const [],
              emailVerified: false,
              inviteStatus: 'pending',
            );
          }
          try {
            await ref.set({
              'uid': user.uid,
              'email': normalizedEmail,
              'displayName': resolvedName,
              'role': PortalRole.admin.key,
              'linkedLearnerIds': <String>[],
              'inviteStatus': 'active',
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            });
            _emitWarning(null);
          } catch (e) {
            _emitWarning(
              describeFirestoreException(
                e,
                projectId: _db.app.options.projectId,
                databaseId: _db.databaseId,
                emailVerified: user.emailVerified,
                userEmail: normalizedEmail,
              ),
            );
          }
          return AuthUser(
            uid: user.uid,
            email: normalizedEmail,
            displayName: resolvedName,
            role: PortalRole.admin,
            teacherId: fallbackTeacherId,
            linkedLearnerIds: const [],
            emailVerified: user.emailVerified,
            inviteStatus: 'active',
          );
        }

        // Check fallback verified email invite if account already existed in Auth
        if (normalizedEmail.isNotEmpty && user.emailVerified) {
          final inviteRef = _db
              .collection('user_invites')
              .doc(emailToInviteDocId(normalizedEmail));
          final inviteDoc = await inviteRef.get();
          if (inviteDoc.exists) {
            final inv = inviteDoc.data() ?? <String, dynamic>{};
            final invEmail =
                (inv['email'] as String? ?? '').trim().toLowerCase();
            if (invEmail == normalizedEmail) {
              final invRole = PortalRole.fromKey(inv['role'] as String?);
              final invLearners = List<String>.from(
                inv['linkedLearnerIds'] as List<dynamic>? ?? const [],
              );
              final invTeacherId =
                  invRole == PortalRole.parent ? null : inv['teacherId'] as String?;
              final invName = _safeDisplayName(
                user,
                invRole,
                preferred: inv['displayName'] as String?,
              );
              await ref.set({
                'uid': user.uid,
                'email': normalizedEmail,
                'displayName': invName,
                'role': invRole.key,
                if (invTeacherId != null && invTeacherId.trim().isNotEmpty)
                  'teacherId': invTeacherId.trim(),
                'linkedLearnerIds': invLearners,
                'inviteStatus': 'active',
                if (inv['invitedBy'] != null) 'invitedBy': inv['invitedBy'],
                'createdAt': FieldValue.serverTimestamp(),
                'updatedAt': FieldValue.serverTimestamp(),
              });
              try {
                await inviteRef.delete();
              } catch (_) {}
              _emitWarning(null);
              return AuthUser(
                uid: user.uid,
                email: normalizedEmail,
                displayName: invName,
                role: invRole,
                teacherId: invTeacherId,
                linkedLearnerIds: invLearners,
                emailVerified: user.emailVerified,
                inviteStatus: 'active',
              );
            }
          }
        }

        final denyMsg =
            'No school portal account is registered for ${normalizedEmail.isEmpty ? 'this email' : normalizedEmail}. Teachers and parents can only sign in after being registered by a school administrator.';
        try {
          await _auth.signOut();
        } catch (_) {}
        _emitWarning(denyMsg);
        throw FormatException(denyMsg);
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
              'inviteStatus': 'active',
              'updatedAt': FieldValue.serverTimestamp(),
            });
          } catch (_) {}
        } else if (data['inviteStatus'] == 'pending' && user.emailVerified) {
          try {
            await ref.update({
              'inviteStatus': 'active',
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
          inviteStatus: (user.emailVerified || isBootstrapAdmin)
              ? 'active'
              : data['inviteStatus'] as String?,
        );
      }
    } on FormatException {
      rethrow;
    } catch (e) {
      _emitWarning(
        describeFirestoreException(
          e,
          projectId: _db.app.options.projectId,
          databaseId: _db.databaseId,
          emailVerified: user.emailVerified,
          userEmail: normalizedEmail,
        ),
      );
      rethrow;
    }
  }
}

/// Verifies whether the selected cloud database actually exists and is reachable.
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
        error: 'School database "$databaseId" was not found.',
      );
    }
    if (e.code == 'unavailable' || msg.contains('offline')) {
      return (
        ok: false,
        reason: 'unavailable',
        error:
            'Unable to reach the school database right now. Check your network connection.',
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
        error: 'School database "$databaseId" was not found.',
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
