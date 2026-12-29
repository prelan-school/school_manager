import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/widgets/blocking_lottie_overlay.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../data/firebase_auth_repository.dart';
import '../data/phone_auth_service.dart';
import '../domain/auth_user.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _smsCodeCtrl = TextEditingController();
  final _newPhonePassCtrl = TextEditingController();

  bool _usePhoneAuth = false;
  bool _phoneSmsMode = false;
  bool _smsSent = false;
  ConfirmationResult? _confirmationResult;

  bool _isResetMode = false;
  bool _obscurePassword = true;
  bool _obscureNewPhonePass = true;
  bool _loading = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _smsCodeCtrl.dispose();
    _newPhonePassCtrl.dispose();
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
        return _usePhoneAuth
            ? 'Invalid phone number or password. If this is your first time signing in or you forgot your password, use "Activate / Reset Password with SMS".'
            : 'Invalid email or password. Check your credentials, contact your school administrator, or request a password reset link.';
      case 'invalid-phone-number':
        return 'Enter a valid phone number (for example 0712 401 218 or +254712401218).';
      case 'invalid-verification-code':
        return 'The 6-digit SMS code is incorrect. Check the message and try again.';
      case 'code-expired':
      case 'session-expired':
        return 'That SMS code has expired. Request a new code and try again.';
      case 'captcha-check-failed':
        return 'Security verification failed. Refresh the page and try sending the SMS code again.';
      case 'billing-not-enabled':
        return 'SMS verification is not enabled on the school project yet. Contact your school administrator.';
      case 'quota-exceeded':
        return 'SMS sending limit reached temporarily. Wait a bit and try again.';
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

  Future<void> _submitPhonePasswordSignIn() async {
    final digits = normalizeKenyaPhoneDigits(_phoneCtrl.text);
    if (digits == null) {
      setState(() {
        _error =
            'Enter a valid phone number (for example 0712 401 218 or +254712401218).';
        _info = null;
      });
      return;
    }
    if (_passwordCtrl.text.isEmpty) {
      setState(() {
        _error = 'Enter your password.';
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
      final syntheticEmail = phoneToSyntheticEmail(digits);
      final repo = FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
        onFirestoreWarning: (msg) {
          ref.read(firebaseAuthSyncWarningProvider.notifier).state = msg;
        },
      );
      await UiBlockingController.instance.run(
        () => repo.signInWithEmail(syntheticEmail, _passwordCtrl.text),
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
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendPhoneSmsCode() async {
    final digits = normalizeKenyaPhoneDigits(_phoneCtrl.text);
    if (digits == null) {
      setState(() {
        _error =
            'Enter a valid phone number (for example 0712 401 218 or +254712401218).';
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
      final e164 = phoneToE164(digits);
      final auth = ref.read(activeFirebaseAuthProvider);
      final result = await UiBlockingController.instance.run(
        () => auth.signInWithPhoneNumber(e164),
        message: 'Sending SMS verification code...',
      );
      if (mounted) {
        setState(() {
          _confirmationResult = result;
          _smsSent = true;
          _smsCodeCtrl.clear();
          _newPhonePassCtrl.clear();
          _info =
              'SMS code sent to $e164. Enter the 6-digit code and choose a password to use for future sign-ins.';
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not send SMS code: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifySmsAndSetPassword() async {
    final code = _smsCodeCtrl.text.trim();
    final newPass = _newPhonePassCtrl.text;
    final confirmation = _confirmationResult;

    if (confirmation == null) {
      setState(() {
        _smsSent = false;
        _error = 'Request a new SMS verification code first.';
        _info = null;
      });
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _error = 'Enter the 6-digit verification code from your SMS.';
        _info = null;
      });
      return;
    }
    if (newPass.length < 8) {
      setState(() {
        _error = 'New password must be at least 8 characters.';
        _info = null;
      });
      return;
    }
    if (newPass.length > 128) {
      setState(() {
        _error = 'Password is too long (max 128 characters).';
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
      final auth = ref.read(activeFirebaseAuthProvider);
      await UiBlockingController.instance.run(() async {
        await confirmation.confirm(code);
        await completePhonePasswordAuth(auth: auth, password: newPass);
      }, message: 'Verifying code and saving password...');

      ref.read(firebaseAuthSyncWarningProvider.notifier).state = null;
      ref.read(demoSessionProvider.notifier).state = null;
      ref.invalidate(currentUserProvider);
      if (mounted) {
        PortalNavigator.go(context, '/');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Verification failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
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
      if (refreshed != null &&
          (refreshed.emailVerified || refreshed.isDemoMode)) {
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
    // final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final userAsync = ref.watch(currentUserProvider);
    final activeUser = userAsync.value;

    if (activeUser != null &&
        (activeUser.emailVerified || activeUser.isDemoMode)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          PortalNavigator.go(context, '/');
        }
      });
      return Scaffold(
        backgroundColor: p.canvas,
        body: ScholaLottiePlaceholder(
          title: 'Opening dashboard...',
          subtitle: 'Signed in as ${activeUser.email}',
        ),
      );
    }

    final unverifiedSignedInUser =
        (!_phoneSmsMode &&
                !_loading &&
                activeUser != null &&
                !activeUser.emailVerified &&
                !activeUser.isDemoMode)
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
                  const SizedBox(height: 12),
                  if (isTwoCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: _buildLeftColumn(context)),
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
              'School Portal',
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
          'Sign in with your school-registered email, phone number, or Google',
          style: TextStyle(fontSize: 13.5, height: 1.5, color: p.textSecondary),
        ),
        const SizedBox(height: 20),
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
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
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
                  _loading ? tr('Checking...') : tr("I've Verified — Continue"),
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

          Align(
            alignment: Alignment.centerLeft,
            child: ScholaSegmentedSwitch<String>(
              compact: true,
              selected: _usePhoneAuth ? 'phone' : 'email',
              options: [
                ScholaSegmentOption(
                  value: 'email',
                  label: tr('Email'),
                  icon: Icons.mail_outline,
                ),
                ScholaSegmentOption(
                  value: 'phone',
                  label: tr('Phone'),
                  icon: Icons.phone_outlined,
                ),
              ],
              onChanged: (mode) {
                if (_loading) return;
                setState(() {
                  _usePhoneAuth = mode == 'phone';
                  _isResetMode = false;
                  _phoneSmsMode = false;
                  _smsSent = false;
                  _confirmationResult = null;
                  _error = null;
                  _info = null;
                });
              },
            ),
          ),

          const SizedBox(height: 14),

          if (_usePhoneAuth)
            ..._buildPhoneAuthFields(context)
          else
            ..._buildEmailAuthFields(context),
        ],
      ),
    );
  }

  List<Widget> _buildEmailAuthFields(BuildContext context) {
    final p = context.schola;
    return [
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
                    ? tr(
                        'Request a Firebase password reset link for your registered email.',
                      )
                    : tr(
                        'For registered administrators, teachers, and parents.',
                      ),
                style: TextStyle(fontSize: 12, color: p.textMuted),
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
        textInputAction: _isResetMode
            ? TextInputAction.done
            : TextInputAction.next,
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
              tooltip: _obscurePassword
                  ? tr('Show password')
                  : tr('Hide password'),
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
      ..._buildAuthFeedbackBanners(p),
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
    ];
  }

  List<Widget> _buildPhoneAuthFields(BuildContext context) {
    final p = context.schola;
    return [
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
                _phoneSmsMode
                    ? tr('Activate or Reset with SMS')
                    : tr('Sign In with Phone'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _phoneSmsMode
                    ? tr(
                        'Verify your invited phone number once and set your password.',
                      )
                    : tr(
                        'Daily sign-in uses your phone number and password (no SMS needed).',
                      ),
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ],
          ),
          if (!_phoneSmsMode)
            TextButton(
              onPressed: _loading
                  ? null
                  : () {
                      setState(() {
                        _phoneSmsMode = true;
                        _smsSent = false;
                        _confirmationResult = null;
                        _passwordCtrl.clear();
                        _error = null;
                        _info = null;
                      });
                    },
              child: Text(
                tr('Activate / Reset Password with SMS'),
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
          _phoneSmsMode
              ? (_smsSent
                  ? 'Enter the 6-digit SMS code we sent, then choose a password (at least 8 characters). Future logins will use your phone number and this password without requesting SMS.'
                  : 'First-time access is invite-only. Enter the phone number registered by your school administrator to receive a one-time SMS verification code.')
              : 'First time signing in with your phone number, or forgot your password? Click "Activate / Reset Password with SMS" above.',
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: p.textSecondary,
          ),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _phoneCtrl,
        enabled: !(_phoneSmsMode && _smsSent),
        keyboardType: TextInputType.phone,
        textInputAction:
            _phoneSmsMode ? TextInputAction.done : TextInputAction.next,
        onSubmitted: (_) {
          if (_phoneSmsMode && !_smsSent && !_loading) {
            _sendPhoneSmsCode();
          }
        },
        decoration: InputDecoration(
          labelText: tr('Phone Number *'),
          hintText: '0712 401 218',
          prefixIcon: const Icon(Icons.phone_outlined, size: 18),
        ),
      ),
      if (!_phoneSmsMode) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _passwordCtrl,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_loading) {
              _submitPhonePasswordSignIn();
            }
          },
          decoration: InputDecoration(
            labelText: tr('Password *'),
            hintText: tr('Enter password'),
            prefixIcon: const Icon(Icons.lock_outline, size: 18),
            suffixIcon: IconButton(
              tooltip: _obscurePassword
                  ? tr('Show password')
                  : tr('Hide password'),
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
      ] else if (_smsSent) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _smsCodeCtrl,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          maxLength: 6,
          decoration: InputDecoration(
            labelText: tr('6-Digit SMS Code *'),
            hintText: '123456',
            counterText: '',
            prefixIcon: const Icon(Icons.sms_outlined, size: 18),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _newPhonePassCtrl,
          obscureText: _obscureNewPhonePass,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_loading) {
              _verifySmsAndSetPassword();
            }
          },
          decoration: InputDecoration(
            labelText: tr('New Password *'),
            hintText: tr('At least 8 characters'),
            prefixIcon: const Icon(Icons.lock_outline, size: 18),
            suffixIcon: IconButton(
              tooltip: _obscureNewPhonePass
                  ? tr('Show password')
                  : tr('Hide password'),
              icon: Icon(
                _obscureNewPhonePass
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
              onPressed: () => setState(
                () => _obscureNewPhonePass = !_obscureNewPhonePass,
              ),
            ),
          ),
        ),
      ],
      ..._buildAuthFeedbackBanners(p),
      const SizedBox(height: 16),
      Wrap(
        alignment: _phoneSmsMode ? WrapAlignment.spaceBetween : WrapAlignment.end,
        spacing: 10,
        runSpacing: 10,
        children: [
          if (_phoneSmsMode)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _loading
                      ? null
                      : () {
                          setState(() {
                            _phoneSmsMode = false;
                            _smsSent = false;
                            _confirmationResult = null;
                            _error = null;
                            _info = null;
                          });
                        },
                  child: Text(tr('Back to Sign In')),
                ),
                if (_smsSent)
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () {
                            setState(() {
                              _smsSent = false;
                              _confirmationResult = null;
                              _smsCodeCtrl.clear();
                              _error = null;
                              _info = null;
                            });
                          },
                    child: Text(tr('Change number / Resend')),
                  ),
              ],
            ),
          FilledButton(
            onPressed: _loading
                ? null
                : () {
                    if (!_phoneSmsMode) {
                      _submitPhonePasswordSignIn();
                    } else if (!_smsSent) {
                      _sendPhoneSmsCode();
                    } else {
                      _verifySmsAndSetPassword();
                    }
                  },
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 22,
                vertical: 13,
              ),
            ),
            child: Text(
              _loading
                  ? tr('Please wait...')
                  : (!_phoneSmsMode
                      ? tr('Sign In')
                      : (!_smsSent
                          ? tr('Send SMS Code')
                          : tr('Verify & Set Password'))),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildAuthFeedbackBanners(ScholaPalette p) {
    return [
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
    ];
  }
}
