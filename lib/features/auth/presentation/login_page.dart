import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/core/ecs/school_entity.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../data/firebase_auth_repository.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _loading = false;
  PortalRole _selectedRole = PortalRole.teacher;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _nameCtrl.dispose();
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
        return 'Invalid email or password. If registering for the first time, switch to "Create Account" above.';
      case 'email-already-in-use':
        return 'An account already exists for this email. Switch to "Sign In" instead.';
      case 'weak-password':
        return 'Password is too weak. Use at least 6 characters.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }

  Future<void> _submitEmail() async {
    final validationError = validateAuthInputs(
      isRegister: _isRegister,
      email: _emailCtrl.text,
      password: _passwordCtrl.text,
      confirmPassword: _confirmPasswordCtrl.text,
      displayName: _nameCtrl.text,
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
      if (_isRegister) {
        await repo.registerWithEmail(
          _emailCtrl.text,
          _passwordCtrl.text,
          _nameCtrl.text,
          requestedRole: _selectedRole,
        );
      } else {
        await repo.signInWithEmail(_emailCtrl.text, _passwordCtrl.text);
      }
      ref.read(demoSessionProvider.notifier).state = null;
      if (mounted) {
        PortalNavigator.go(context, '/');
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _friendlyAuthError(e));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Authentication error: $e');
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
      await repo.signInWithGoogle();
      ref.read(demoSessionProvider.notifier).state = null;
      if (mounted) {
        PortalNavigator.go(context, '/');
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _friendlyAuthError(e));
    } catch (e) {
      setState(() => _error = 'Google Sign-In error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _error = 'Enter your email address above first to reset your password.';
        _info = null;
      });
      return;
    }
    if (!_ensureFirebaseReady()) {
      setState(() {
        _error =
            'Password reset is unavailable right now. Please check your connection and try again.';
        _info = null;
      });
      return;
    }
    try {
      await FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
      ).sendPasswordResetEmail(email);
      setState(() {
        _error = null;
        _info = 'Password reset link sent to $email.';
      });
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _friendlyAuthError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final authWarning = ref.watch(firebaseAuthSyncWarningProvider);
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;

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
                    child: Tooltip(
                      message: isDark
                          ? 'Switch to Light Mode'
                          : 'Switch to Dark Mode',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          ref.read(themeModeProvider.notifier).state = isDark
                              ? ThemeMode.light
                              : ThemeMode.dark;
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
                  ),
                  const SizedBox(height: 12),
                  if (isTwoCol)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: _buildLeftColumn(context)),
                        const SizedBox(width: 32),
                        Expanded(
                          flex: 7,
                          child: _buildRightAuthCard(
                            context: context,
                            authWarning: authWarning,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _buildLeftColumn(context),
                    const SizedBox(height: 24),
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
          'Sign in with Google or your school email to stay connected with daily classes, schemes of work, assessments, and family updates.',
          style: TextStyle(fontSize: 13.5, height: 1.5, color: p.textSecondary),
        ),
        const SizedBox(height: 20),

        // Role Overview card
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
                    'Full school calendar management, class teachers, class-scoped schemes, teacher coverage matrix, parents directory, archive recovery, and activity history.',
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
          style: TextStyle(fontSize: 12, height: 1.4, color: p.textSecondary),
        ),
      ],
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
                  'Continue with Google',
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

          // Sign In / Create Account switch + Forgot Password
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              ScholaSegmentedSwitch<bool>(
                compact: true,
                selected: _isRegister,
                options: const [
                  ScholaSegmentOption(value: false, label: 'Sign In'),
                  ScholaSegmentOption(value: true, label: 'Create Account'),
                ],
                onChanged: (next) {
                  setState(() {
                    _isRegister = next;
                    _error = null;
                    _info = null;
                  });
                },
              ),
              if (!_isRegister)
                TextButton(
                  onPressed: _loading ? null : _forgotPassword,
                  child: const Text(
                    'Forgot password?',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 16),

          if (_isRegister) ...[
            TextField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Full Name *',
                hintText: 'e.g. Samuel Ochieng',
                prefixIcon: Icon(Icons.person_outline, size: 18),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Account Role',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: PortalRole.values.map((r) {
                final selected = _selectedRole == r;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: r == PortalRole.values.last ? 0 : 8,
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _selectedRole = r),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? p.primarySoftBg : p.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? p.primary : p.border,
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        child: Text(
                          r.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selected ? p.primary : p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Text(switch (_selectedRole) {
              PortalRole.admin =>
                'Administrator accounts require confirmation from the primary school administrator.',
              PortalRole.teacher =>
                'Your teacher role request is saved for school administrator confirmation.',
              PortalRole.parent =>
                'Guardian accounts are linked to enrolled children by the school.',
            }, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            const SizedBox(height: 14),
          ],

          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email Address *',
              hintText: 'name@school.edu',
              prefixIcon: Icon(Icons.mail_outline, size: 18),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            textInputAction: _isRegister
                ? TextInputAction.next
                : TextInputAction.done,
            onSubmitted: (_) {
              if (!_isRegister && !_loading) {
                _submitEmail();
              }
            },
            decoration: InputDecoration(
              labelText: 'Password *',
              hintText: 'Enter password',
              prefixIcon: const Icon(Icons.lock_outline, size: 18),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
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
          if (_isRegister) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _confirmPasswordCtrl,
              obscureText: _obscureConfirm,
              onSubmitted: (_) {
                if (!_loading) {
                  _submitEmail();
                }
              },
              decoration: InputDecoration(
                labelText: 'Confirm Password *',
                hintText: 'Re-enter password',
                prefixIcon: const Icon(Icons.lock_outline, size: 18),
                suffixIcon: IconButton(
                  tooltip: _obscureConfirm ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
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
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _loading ? null : _submitEmail,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 13,
                ),
              ),
              child: Text(
                _loading
                    ? 'Please wait...'
                    : (_isRegister ? 'Create Account' : 'Sign In'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
