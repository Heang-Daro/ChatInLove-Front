import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../provider/LanguageProvider.dart';
import '../service/CallKitService.dart';
import '../util/GoogleGLogo.dart';
import '../util/PwaInstallHelper.dart';
import '../util/google_sign_in_button.dart';
import 'RegisterScreen.dart';

class LoginScreen extends StatefulWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;

  const LoginScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _passwordVisible = false;
  bool _submittedOnce = false;
  bool _submittingLogin = false;
  bool _submittingGoogle = false;
  bool _handledAuthSuccess = false;
  AuthProvider? _authProvider;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _authProvider = context.read<AuthProvider>()..addListener(_onAuthChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _authProvider?.clearError();
    });
  }

  void _onAuthChanged() {
    if (!mounted || _handledAuthSuccess) return;
    final auth = _authProvider;
    if (auth == null || !auth.isAuthenticated) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _handledAuthSuccess) return;
      final currentRoute = ModalRoute.of(context);
      if (currentRoute != null && !currentRoute.isCurrent) return;
      unawaited(_onAuthSuccess(auth));
    });
  }

  @override
  void dispose() {
    _authProvider?.removeListener(_onAuthChanged);
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _onAuthSuccess(AuthProvider authProvider) async {
    if (_handledAuthSuccess) return;
    _handledAuthSuccess = true;
    TextInput.finishAutofillContext();
    final conversationProvider = context.read<ConversationProvider>();
    conversationProvider.initSocket(authProvider);
    CallKitService.requestPermissions();
    authProvider.syncPushTokens();
  }

  Future<void> _handleLogin() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isLoading || authProvider.isInAuthCooldown) return;
    FocusScope.of(context).unfocus();
    authProvider.clearError();
    setState(() {
      _submittedOnce = true;
      _inlineError = null;
    });
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _submittingLogin = true);
    final bool success;
    try {
      success = await authProvider.login(
        _emailController.text.trim(),
        _passwordController.text,
      );
    } finally {
      if (mounted) setState(() => _submittingLogin = false);
    }

    if (!mounted) return;
    if (success) {
      await _onAuthSuccess(authProvider);
    } else {
      setState(() {
        _inlineError =
            authProvider.errorMessage ?? 'Login failed. Please try again.';
      });
    }
  }

  Future<void> _handleGoogleSignIn() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isLoading || authProvider.isInAuthCooldown) return;
    FocusScope.of(context).unfocus();
    authProvider.clearError();
    setState(() {
      _inlineError = null;
      _submittingGoogle = true;
    });

    final bool success;
    try {
      success = await authProvider.loginWithGoogle();
    } finally {
      if (mounted) setState(() => _submittingGoogle = false);
    }

    if (!mounted) return;
    if (success) {
      await _onAuthSuccess(authProvider);
    } else if (authProvider.errorMessage != null) {
      setState(() => _inlineError = authProvider.errorMessage);
    }
  }

  String? _validateEmail(String? value, LanguageProvider lang) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return lang.tr('enter_email');
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return lang.tr('invalid_email');
    }
    return null;
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: Colors.pinkAccent),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.35),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.pinkAccent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.error, width: 1.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final lang = context.watch<LanguageProvider>();
    final colors = Theme.of(context).colorScheme;
    final busy = authProvider.isLoading || _submittingLogin || _submittingGoogle;
    final blocked = busy || authProvider.isInAuthCooldown;
    final displayError = _inlineError ?? authProvider.errorMessage;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final webGoogleButton = buildWebGoogleSignInButton(
      isDark: isDark,
      disabled: blocked,
      isLoading: busy,
      isSignUp: false,
      disabledLabel: authProvider.isInAuthCooldown
          ? 'Wait ${authProvider.authCooldownRemainingSeconds}s'
          : lang.tr('continue_with_google'),
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: lang.tr('choose_language'),
          onPressed: busy ? null : () => lang.reopenWelcome(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  autovalidateMode: _submittedOnce
                      ? AutovalidateMode.onUserInteraction
                      : AutovalidateMode.disabled,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: Colors.pinkAccent.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            size: 38,
                            color: Colors.pinkAccent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        lang.tr('welcome_back'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.pinkAccent,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        lang.tr('sign_in_subtitle'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 32),
                      if (displayError != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colors.errorContainer.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: colors.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  displayError,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: _emailController,
                        focusNode: _emailFocus,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                        autofillHints: const [AutofillHints.username],
                        autocorrect: false,
                        style: TextStyle(color: colors.onSurface),
                        decoration: _fieldDecoration(
                          label: lang.tr('email'),
                          hint: 'you@gmail.com',
                          icon: Icons.mail_outline_rounded,
                        ),
                        validator: (v) => _validateEmail(v, lang),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        focusNode: _passwordFocus,
                        obscureText: !_passwordVisible,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        enableSuggestions: false,
                        autocorrect: false,
                        style: TextStyle(color: colors.onSurface),
                        onFieldSubmitted: (_) {
                          if (!blocked) _handleLogin();
                        },
                        decoration: _fieldDecoration(
                          label: lang.tr('password'),
                          hint: lang.tr('password_hint'),
                          icon: Icons.lock_outline_rounded,
                          suffixIcon: IconButton(
                            tooltip: _passwordVisible
                                ? 'Hide password'
                                : 'Show password',
                            onPressed: () => setState(
                              () => _passwordVisible = !_passwordVisible,
                            ),
                            icon: Icon(
                              _passwordVisible
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        validator: (value) => value == null || value.isEmpty
                            ? lang.tr('enter_password')
                            : null,
                      ),
                      const SizedBox(height: 26),
                      SizedBox(
                        height: 54,
                        child: FilledButton(
                          onPressed: blocked ? null : _handleLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.pinkAccent,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                Colors.pinkAccent.withValues(alpha: 0.55),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: _submittingLogin
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  authProvider.isInAuthCooldown
                                      ? 'Wait ${authProvider.authCooldownRemainingSeconds}s'
                                      : lang.tr('sign_in'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(child: Divider(color: colors.outlineVariant)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              lang.tr('or'),
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(child: Divider(color: colors.outlineVariant)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 52,
                        child: webGoogleButton ??
                            OutlinedButton(
                              onPressed: blocked ? null : _handleGoogleSignIn,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: colors.onSurface,
                                side: BorderSide(color: colors.outlineVariant),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: _submittingGoogle
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.pinkAccent,
                                      ),
                                    )
                                  : Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const GoogleGLogo(size: 20),
                                        const SizedBox(width: 10),
                                        Text(
                                          lang.tr('continue_with_google'),
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            lang.tr('dont_have_account'),
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () async {
                                      authProvider.clearError();
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => RegisterScreen(
                                            onThemeChanged:
                                                widget.onThemeChanged,
                                            currentThemeMode:
                                                widget.currentThemeMode,
                                          ),
                                        ),
                                      );
                                      if (mounted &&
                                          !authProvider.isAuthenticated) {
                                        authProvider.clearError();
                                      }
                                    },
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.pinkAccent,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                            ),
                            child: Text(
                              lang.tr('create_account'),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const PwaInstallBanner(asCard: true),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
