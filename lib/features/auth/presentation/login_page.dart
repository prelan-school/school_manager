import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/widgets/blocking_lottie_overlay.dart';
import '../../../core/widgets/deferred_route_view.dart';
import '../../../core/widgets/user_guide_dialog.dart' deferred as user_guide_dialog;
import '../data/firebase_auth_repository.dart';
import '../domain/auth_user.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isResetMode = false;
  bool _obscurePassword = true;
  bool _loading = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool _ensureFirebaseReady() {
    if (ref.read(firebaseReadyProvider)) {
      return true;
    }
    if (Firebase.apps.isNotEmpty) {
      ref.read(firebaseReadyProvider.notifier).state = true;
      return true;
    }
    return false;
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'operation-not-allowed':
        return 'This sign-in method is currently unavailable. Please contact your school administrator.';
      case 'unauthorized-domain':
        return 'Sign-in is not enabled for this web address. Please contact your school administrator.';
      case 'popup-blocked':
        return 'Google Sign-In popup was blocked by your browser. Allow popups for this site and try again.';
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Invalid email or password. Check your credentials, contact your school administrator, or request a password reset link.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a moment and try again.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }

  Future<void> _submitForm() async {
    final trimmedEmail = _emailCtrl.text.trim();
    if (_isResetMode) {
      final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
      if (!emailPattern.hasMatch(trimmedEmail)) {
        setState(() {
          _error = 'Enter a valid email address.';
          _info = null;
        });
        return;
      }
      if (!_ensureFirebaseReady()) {
        setState(() {
          _error =
              'School cloud sign-in is unavailable right now. Please check your connection and try again.';
          _info = null;
        });
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
        _info = null;
      });
      try {
        await UiBlockingController.instance.run(
          () => FirebaseAuthRepository(
            ref.read(activeFirebaseAuthProvider),
            ref.read(activeFirestoreProvider),
          ).sendPasswordResetEmail(trimmedEmail),
          message: 'Sending reset email...',
        );
        if (mounted) {
          setState(() {
            _isResetMode = false;
            _error = null;
            _info =
                'Reset link requested for $trimmedEmail. Check your Inbox and Spam/Junk folders, or contact your school administrator for assistance.';
          });
        }
      } on FirebaseAuthException catch (e) {
        if (mounted) setState(() => _error = _friendlyAuthError(e));
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }

    final validationError = validateAuthInputs(
      isRegister: false,
      email: _emailCtrl.text,
      password: _passwordCtrl.text,
    );
    if (validationError != null) {
      setState(() {
        _error = validationError;
        _info = null;
      });
      return;
    }

    if (!_ensureFirebaseReady()) {
      setState(() {
        _error =
            'School cloud sign-in is unavailable right now. Please check your connection and try again.';
        _info = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });

    try {
      final repo = FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
        onFirestoreWarning: (msg) {
          ref.read(firebaseAuthSyncWarningProvider.notifier).state = msg;
        },
      );
      await UiBlockingController.instance.run(
        () => repo.signInWithEmail(_emailCtrl.text, _passwordCtrl.text),
        message: 'Signing you in...',
      );
      ref.read(demoSessionProvider.notifier).state = null;
      if (mounted) {
        PortalNavigator.go(context, '/');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Authentication error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _submitGoogle() async {
    if (!_ensureFirebaseReady()) {
      setState(
        () => _error =
            'Google Sign-In is unavailable right now. Please check your connection and try again.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      final repo = FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
        onFirestoreWarning: (msg) {
          ref.read(firebaseAuthSyncWarningProvider.notifier).state = msg;
        },
      );
      await UiBlockingController.instance.run(
        () => repo.signInWithGoogle(),
        message: 'Signing in with Google...',
      );
      ref.read(demoSessionProvider.notifier).state = null;
      if (mounted) {
        PortalNavigator.go(context, '/');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Google Sign-In error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _resendVerificationEmail() async {
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      await FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
      ).resendVerificationEmail();
      if (mounted) {
        setState(() {
          _info =
              'Verification email sent. Check your Inbox and Spam/Junk folders, open the link, then click "I\'ve Verified".';
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not send verification email: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _checkVerificationAndContinue() async {
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      final refreshed = await FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
      ).reloadCurrentUser();
      if (!mounted) return;
      if (refreshed != null && (refreshed.emailVerified || refreshed.isDemoMode)) {
        ref.read(firebaseAuthSyncWarningProvider.notifier).state = null;
        ref.invalidate(currentUserProvider);
        PortalNavigator.go(context, '/');
        return;
      }
      setState(() {
        _error =
            'Your email is not verified yet. Open the verification link in your inbox first, then try again.';
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Verification check failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOutFromGate() async {
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      ref.read(demoSessionProvider.notifier).state = null;
      await FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
      ).signOut();
      ref.invalidate(currentUserProvider);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not sign out: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    final p = context.schola;
    final authWarning = ref.watch(firebaseAuthSyncWarningProvider);
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final userAsync = ref.watch(currentUserProvider);
    final activeUser = userAsync.value;

    if (activeUser != null && (activeUser.emailVerified || activeUser.isDemoMode)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          PortalNavigator.go(context, '/');
        }
      });
      return Scaffold(
        backgroundColor: p.canvas,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_user_outlined, size: 32, color: p.primary),
              const SizedBox(height: 12),
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(height: 12),
              Text(
                'Signed in as ${activeUser.email}. Opening dashboard...',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final unverifiedSignedInUser =
        (activeUser != null && !activeUser.emailVerified && !activeUser.isDemoMode)
            ? activeUser
            : null;

    final width = MediaQuery.sizeOf(context).width;
    final isTwoCol = width >= 900;

    return Scaffold(
      backgroundColor: p.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: width >= 640 ? 24 : 16,
            vertical: width >= 900 ? 40 : 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1024),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Tooltip(
                          message: 'Open User Guide (Web & PDF)',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => runDeferredAction(
                              context,
                              moduleKey: 'user_guide_dialog',
                              loadLibrary: user_guide_dialog.loadLibrary,
                              action: (ctx) => user_guide_dialog
                                  .showScholaUserGuideDialog(ctx),
                            ),
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.inputBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.menu_book_outlined,
                                    size: 16,
                                    color: p.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'User Guide',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Tooltip(
                          message: tr('Switch language'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                ref.read(langProvider.notifier).toggle(),
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.inputBorder),
                              ),
                              child: Text(
                                ref.read(langProvider) == Lang.en
                                    ? 'Kiswahili'
                                    : 'English',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Tooltip(
                          message: isDark
                              ? 'Switch to Light Mode'
                              : 'Switch to Dark Mode',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              ref.read(themeModeProvider.notifier).state =
                                  isDark ? ThemeMode.light : ThemeMode.dark;
                            },
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.inputBorder),
                              ),
                              child: Icon(
                                isDark
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                                size: 17,
                                color: isDark
                                    ? const Color(0xFFF59E0B)
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (isTwoCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: _buildLeftColumn(context),
                        ),
                        const SizedBox(width: 32),
                        Expanded(
                          flex: 7,
                          child: unverifiedSignedInUser != null
                              ? _buildVerificationGateCard(
                                  context: context,
                                  user: unverifiedSignedInUser,
                                  authWarning: authWarning,
                                )
                              : _buildRightAuthCard(
                                  context: context,
                                  authWarning: authWarning,
                                ),
                        ),
                      ],
                    )
                  else ...[
                    _buildLeftColumn(context),
                    const SizedBox(height: 24),
                    if (unverifiedSignedInUser != null)
                      _buildVerificationGateCard(
                        context: context,
                        user: unverifiedSignedInUser,
                        authWarning: authWarning,
                      )
                    else
                      _buildRightAuthCard(
                        context: context,
                        authWarning: authWarning,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeftColumn(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.school_outlined, color: p.primary, size: 26),
            const SizedBox(width: 8),
            Text(
              'Schola',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'School Operations & Curriculum Portal',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            height: 1.2,
            letterSpacing: -0.4,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Sign in with your school-registered email and password (or Google) to access daily classes, schemes of work, assessments, and family updates.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 20),

        ScholaCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SCHOOL ACCESS OVERVIEW',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 12),
              _roleDesc(
                context,
                title: 'Administrator',
                desc:
                    'Registers staff and parent emails, manages calendar events, class teachers, class-scoped schemes, coverage matrix, and archive recovery.',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: p.divider),
              ),
              _roleDesc(
                context,
                title: 'Teacher',
                desc:
                    'Class schemes and substrands, class calendar events, lesson delivery tracking, class register, homework diary, and learner assessments.',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: p.divider),
              ),
              _roleDesc(
                context,
                title: 'Parent / Guardian',
                desc:
                    'Access to linked children across classes: event dates, homework diary sign-off, mastery progress charts, timetable, and attendance log.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _roleDesc(
    BuildContext context, {
    required String title,
    required String desc,
  }) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          desc,
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: p.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildVerificationGateCard({
    required BuildContext context,
    required AuthUser user,
    required String? authWarning,
  }) {
    final p = context.schola;
    return ScholaCard(
      radius: 16,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: p.warningSoftBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.warningBorder),
                ),
                child: Icon(
                  Icons.mark_email_unread_outlined,
                  color: p.warning,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Verify Your Email to Continue'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Signed in as ${user.email}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Text(
              'You are signed in, but your email address must be verified before opening the school dashboard. Open the verification link sent to ${user.email}, then click "I\'ve Verified" below (or continue with Google if this is a Google account).',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: p.textSecondary,
              ),
            ),
          ),
          if (authWarning != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.warningSoftBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.warningBorder),
              ),
              child: Text(
                authWarning,
                style: TextStyle(
                  fontSize: 12,
                  color: p.warning,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.dangerSoftBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.dangerBorder),
              ),
              child: Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: p.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.successSoftBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.successBorder),
              ),
              child: Text(
                _info!,
                style: TextStyle(
                  fontSize: 12,
                  color: p.success,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _signOutFromGate,
                icon: const Icon(Icons.logout, size: 16),
                label: Text(tr('Sign Out')),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _resendVerificationEmail,
                icon: const Icon(Icons.send_outlined, size: 16),
                label: Text(tr('Resend Email')),
              ),
              FilledButton.icon(
                onPressed: _loading ? null : _checkVerificationAndContinue,
                icon: const Icon(Icons.verified_outlined, size: 16),
                label: Text(
                  _loading
                      ? tr('Checking...')
                      : tr("I've Verified — Continue"),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRightAuthCard({
    required BuildContext context,
    required String? authWarning,
  }) {
    final p = context.schola;
    return ScholaCard(
      radius: 16,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (authWarning != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.dangerSoftBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.dangerBorder),
              ),
              child: Text(
                authWarning,
                style: TextStyle(
                  fontSize: 12,
                  color: p.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          OutlinedButton(
            onPressed: _loading ? null : _submitGoogle,
            style: OutlinedButton.styleFrom(
              backgroundColor: p.surface,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFF2563EB),
                    shape: BoxShape.circle,
                  ),
                  child: const Text(
                    'G',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Continue with Google'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isResetMode
                        ? tr('Reset Your Password')
                        : tr('Sign In to Your Account'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _isResetMode
                        ? tr('Request a Firebase password reset link for your registered email.')
                        : tr('For registered administrators, teachers, and parents.'),
                    style: TextStyle(
                      fontSize: 12,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              if (!_isResetMode)
                TextButton(
                  onPressed: _loading
                      ? null
                      : () {
                          setState(() {
                            _isResetMode = true;
                            _passwordCtrl.clear();
                            _error = null;
                            _info = null;
                          });
                        },
                  child: Text(
                    tr('Forgot / reset password?'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Text(
              _isResetMode
                  ? 'If you do not receive the reset email within a few minutes (check Spam/Junk), contact your school administrator for account assistance.'
                  : 'Teachers and parents are registered by the school administrator. Sign in with your school credentials or Google, and update your password anytime once signed in.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction:
                _isResetMode ? TextInputAction.done : TextInputAction.next,
            onSubmitted: (_) {
              if (_isResetMode && !_loading) {
                _submitForm();
              }
            },
            decoration: InputDecoration(
              labelText: tr('Email Address *'),
              hintText: 'name@school.edu',
              prefixIcon: const Icon(Icons.mail_outline, size: 18),
            ),
          ),
          if (!_isResetMode) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_loading) {
                  _submitForm();
                }
              },
              decoration: InputDecoration(
                labelText: tr('Password *'),
                hintText: tr('Enter password'),
                prefixIcon: const Icon(Icons.lock_outline, size: 18),
                suffixIcon: IconButton(
                  tooltip:
                      _obscurePassword ? tr('Show password') : tr('Hide password'),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.dangerSoftBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.dangerBorder),
              ),
              child: Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: p.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.successSoftBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.successBorder),
              ),
              child: Text(
                _info!,
                style: TextStyle(
                  fontSize: 12,
                  color: p.success,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: _isResetMode
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.end,
            children: [
              if (_isResetMode)
                OutlinedButton(
                  onPressed: _loading
                      ? null
                      : () {
                          setState(() {
                            _isResetMode = false;
                            _error = null;
                          });
                        },
                  child: Text(tr('Back to Sign In')),
                ),
              FilledButton(
                onPressed: _loading ? null : _submitForm,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 13,
                  ),
                ),
                child: Text(
                  _loading
                      ? tr('Please wait...')
                      : (_isResetMode ? tr('Send Reset Link') : tr('Sign In')),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
