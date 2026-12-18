import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../design/st_theme.dart';
import '../../theme/app_colors.dart';
import '../../widgets/st_logo.dart';
import '../../widgets/auth_text_field.dart';
import '../../widgets/recovery_code_dialog.dart';
import '../../state/auth_session.dart';
import '../../services/admin_auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase_auth_service.dart';
import '../../screens/staff/home_screen.dart';
import '../../screens/admin/admin_home_screen.dart';
import '../../screens/admin/forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.cloudReady});

  final Future<bool>? cloudReady;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AdminAuthService();
  final _supa = SupabaseAuthService();
  bool _signingIn = false;
  bool _slowSignIn = false;
  bool _signedIn = false;

  Future<void> _runSignIn(Future<void> Function() signIn) async {
    if (_signingIn) return;
    final elapsed = Stopwatch()..start();
    setState(() {
      _signingIn = true;
      _slowSignIn = false;
    });
    final slow = Timer(const Duration(seconds: 3), () {
      if (mounted && !_signedIn) setState(() => _slowSignIn = true);
    });
    try {
      if (await widget.cloudReady == false) {
        if (mounted) {
          setState(() => _formError = 'Cloud sign-in is unavailable.');
        }
        return;
      }
      if (mounted) await signIn();
    } finally {
      slow.cancel();
      debugPrint('[perf] sign-in flow: ${elapsed.elapsedMilliseconds} ms');
      if (mounted && !_signedIn) setState(() => _signingIn = false);
    }
  }

  bool _isAdmin = true;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  bool _checking = true;
  bool _adminExists = false;

  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  String? _usernameError;
  String? _passwordError;
  String? _confirmError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _adminExists = true;
    _checking = false;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _switchRole(bool isAdmin) {
    if (_signingIn) return;
    setState(() {
      _isAdmin = isAdmin;
      _clearErrors();
    });
  }

  void _clearErrors() {
    _usernameError = null;
    _passwordError = null;
    _confirmError = null;
    _formError = null;
  }

  Future<void> _submitAdmin() async {
    setState(_clearErrors);
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (!_adminExists) {
      _createAdmin(username, password);
      return;
    }
    await _login(username, password);
  }

  void _createAdmin(String username, String password) {
    final confirm = _confirmController.text;
    setState(() {
      _usernameError = AdminAuthService.validateUsername(username);
      _passwordError = AdminAuthService.validatePassword(password);
      _confirmError = AdminAuthService.validateConfirmation(password, confirm);
    });
    if (_usernameError != null ||
        _passwordError != null ||
        _confirmError != null) {
      return;
    }

    () async {
      try {
        final recoveryCode =
            await _auth.createAdmin(username: username, password: password);
        if (!mounted) return;
        await showRecoveryCodeDialog(context, code: recoveryCode);
        if (!mounted) return;
        _goAdminHome();
      } on AdminAuthException catch (e) {
        if (mounted) setState(() => _formError = e.message);
      }
    }();
  }

  Future<void> _login(String username, String password) async {
    setState(() {
      _usernameError = username.isEmpty ? 'Enter your username' : null;
      _passwordError = password.isEmpty ? 'Enter your password' : null;
    });
    if (_usernameError != null || _passwordError != null) return;

    try {
      final phase = Stopwatch()..start();
      await _supa.signIn(username, password);
      debugPrint(
          '[perf] password authentication: ${phase.elapsedMilliseconds} ms');
      phase.reset();
      if (!mounted) return;
      final role = await _supa.currentRole();
      debugPrint('[perf] role lookup: ${phase.elapsedMilliseconds} ms');
      if (!mounted) return;
      if (role == 'admin') {
        _goAdminHome();
        return;
      }
      setState(() => _formError = 'Role not admin ($role)');
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _formError = e is AuthRetryableFetchException
          ? 'Couldn’t connect. Try again.'
          : e is AuthException
              ? e.message
              : 'Could not sign in. Try again.');
      return;
    }
  }

  Future<void> _goAdminHome() =>
      _openDashboard(const AdminHomeScreen(), AppRole.admin);

  Future<void> _openDashboard(Widget screen, AppRole role,
      {String? userId}) async {
    final reduce = MediaQuery.disableAnimationsOf(context);
    setState(() => _signedIn = true);
    if (!reduce) await Future<void>.delayed(const Duration(milliseconds: 160));
    if (!mounted) return;
    AuthSession.instance.login(role, userId: userId);
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => screen,
      transitionDuration:
          reduce ? Duration.zero : const Duration(milliseconds: 250),
      transitionsBuilder: (_, animation, __, child) {
        final progress = animation.drive(CurveTween(curve: Curves.easeOut));
        return FadeTransition(
            opacity: progress,
            child: SlideTransition(
              position: progress
                  .drive(Tween(begin: const Offset(.04, 0), end: Offset.zero)),
              child: child,
            ));
      },
    ));
  }

  Widget _signInLabel(String idle) {
    if (!_signingIn && !_signedIn) return Text(idle);
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (_signedIn)
        const Icon(Icons.check, size: 18)
      else if (!MediaQuery.disableAnimationsOf(context))
        const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: STTokens.surface)),
      const SizedBox(width: 8),
      Text(_signedIn
          ? 'Signed in'
          : _slowSignIn
              ? 'Still connecting…'
              : 'Signing in…'),
    ]);
  }

  Future<void> _signInStaff() async {
    final username = _usernameController.text.trim().toLowerCase();
    final password = _passwordController.text;
    try {
      final phase = Stopwatch()..start();
      await Supabase.instance.client.auth.signInWithPassword(
          email: '$username@sumantraders.app', password: password);
      debugPrint(
          '[perf] password authentication: ${phase.elapsedMilliseconds} ms');
      phase.reset();
      final row = await Supabase.instance.client
          .from('profiles')
          .select('role, disabled')
          .eq('id', Supabase.instance.client.auth.currentUser!.id)
          .maybeSingle();
      debugPrint('[perf] role lookup: ${phase.elapsedMilliseconds} ms');
      if (!mounted) return;
      if (row == null) {
        await Supabase.instance.client.auth.signOut();
        if (!mounted) return;
        setState(() => _formError = 'No profile found');
        return;
      }
      if (row['role'] != 'staff') {
        await Supabase.instance.client.auth.signOut();
        if (!mounted) return;
        setState(() => _formError = 'This account is not a staff account');
        return;
      }
      if (row['disabled'] == true) {
        await Supabase.instance.client.auth.signOut();
        if (!mounted) return;
        setState(() => _formError = 'This account is disabled. Ask the admin');
        return;
      }
      await _openDashboard(const HomeScreen(), AppRole.staff,
          userId: Supabase.instance.client.auth.currentUser?.id);
    } catch (e) {
      if (!mounted) return;
      final s = e.toString().toLowerCase();
      if (s.contains('socket') ||
          s.contains('host lookup') ||
          s.contains('timeout')) {
        setState(() => _formError = 'Couldn’t connect. Try again.');
      } else if (s.contains('invalid')) {
        setState(() => _formError = 'Wrong username or password');
      } else if (s.contains('42501')) {
        setState(() => _formError = 'Permission denied (42501)');
      } else {
        setState(() => _formError = 'Wrong username or password');
      }
    }
  }

  Widget _segmentToggle() {
    return SizedBox(
      height: 48,
      child: SegmentedButton<bool>(
        segments: const [
          ButtonSegment<bool>(
            value: true,
            label: Text('Admin'),
            icon: Icon(Icons.admin_panel_settings_outlined),
          ),
          ButtonSegment<bool>(
            value: false,
            label: Text('Staff'),
            icon: Icon(Icons.person_outline),
          ),
        ],
        selected: {_isAdmin},
        onSelectionChanged: (selection) => _switchRole(selection.first),
        style: SegmentedButton.styleFrom(
          shape: const StadiumBorder(),
          selectedBackgroundColor: AppColors.darkGreen,
          selectedForegroundColor: STTokens.surface,
          backgroundColor: AppColors.authToggleBg,
          foregroundColor: AppColors.darkGreen,
          side: const BorderSide(color: AppColors.beigeBorder),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.darkGreen,
          ),
        ),
      ),
    );
  }

  Widget _formErrorWidget() {
    if (_formError == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.authError, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _formError!,
              style: const TextStyle(color: AppColors.authError, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _adminForm() {
    if (_checking) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.gold),
        ),
      );
    }

    final isSetup = !_adminExists;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthTextField(
          label: 'Username',
          controller: _usernameController,
          errorText: _usernameError,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Password',
          controller: _passwordController,
          obscureText: _obscurePassword,
          errorText: _passwordError,
          suffixIcon: AuthVisibilityToggle(
            obscure: _obscurePassword,
            onToggle: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
        if (isSetup) ...[
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Confirm password',
            controller: _confirmController,
            obscureText: _obscureConfirm,
            errorText: _confirmError,
            suffixIcon: AuthVisibilityToggle(
              obscure: _obscureConfirm,
              onToggle: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
            ),
          ),
        ] else ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ForgotPasswordScreen(),
                ),
              ),
              child: const Text(
                'Forgot password?',
                style: TextStyle(
                  color: AppColors.darkGreen,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        _formErrorWidget(),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _signingIn ? null : () => _runSignIn(_submitAdmin),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.darkGreen,
            disabledBackgroundColor: AppColors.darkGreen,
            disabledForegroundColor: STTokens.surface,
            foregroundColor: STTokens.surface,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child:
              _signInLabel(isSetup ? 'Create admin account' : 'Login as Admin'),
        ),
      ],
    );
  }

  Widget _header() {
    final topPadding = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: STTokens.headerGradient,
        borderRadius:
            BorderRadius.vertical(bottom: Radius.circular(STTokens.radiusXl)),
      ),
      padding: EdgeInsets.only(
        top: topPadding + 20,
        bottom: 20,
        left: 24,
        right: 24,
      ),
      child: Column(
        children: [
          const StLogo(size: 100, color: AppColors.gold),
          const SizedBox(height: 16),
          Text(
            'Suman Traders',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: STTokens.surface,
                  letterSpacing: 0.8,
                ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Lock auth UI to the light brand palette + light status bar icons,
    // independent of the system dark mode.
    return Theme(
      data: STTheme.light,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.cream,
          body: Column(
            children: [
              _header(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: STCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _segmentToggle(),
                            const SizedBox(height: 24),
                            if (_isAdmin)
                              _adminForm()
                            else
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AuthTextField(
                                      label: 'Username',
                                      controller: _usernameController,
                                      errorText: _usernameError),
                                  const SizedBox(height: 16),
                                  AuthTextField(
                                      label: 'Password',
                                      controller: _passwordController,
                                      obscureText: _obscurePassword,
                                      errorText: _passwordError,
                                      suffixIcon: AuthVisibilityToggle(
                                          obscure: _obscurePassword,
                                          onToggle: () => setState(() =>
                                              _obscurePassword =
                                                  !_obscurePassword))),
                                  const SizedBox(height: 20),
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                        disabledBackgroundColor:
                                            AppColors.darkGreen,
                                        disabledForegroundColor:
                                            STTokens.surface,
                                      ),
                                      onPressed: _signingIn
                                          ? null
                                          : () => _runSignIn(_signInStaff),
                                      child: _signInLabel('Sign in')),
                                  if (_formError != null) _formErrorWidget(),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
