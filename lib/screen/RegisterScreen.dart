import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../provider/LanguageProvider.dart';
import '../service/CallKitService.dart';
import '../util/GoogleGLogo.dart';
import '../util/WelcomeBackground.dart';
import '../util/google_sign_in_button.dart';

class RegisterScreen extends StatefulWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;
  final bool isAddingAccount;

  const RegisterScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
    this.isAddingAccount = false,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _usernameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  bool _passwordVisible = false;
  bool _confirmPasswordVisible = false;
  bool _submittedOnce = false;
  bool _submittingRegister = false;
  bool _submittingGoogle = false;
  bool _handledAuthSuccess = false;
  AuthProvider? _authProvider;
  String? _inlineError;
  String? _emailServerError;

  static const Set<String> _blockedEmailDomains = {
    'example.com',
    'test.com',
    'mailinator.com',
    'tempmail.com',
    'yopmail.com',
    '10minutemail.com',
    'guerrillamail.com',
    'trashmail.com',
    'fakeinbox.com',
    'dispostable.com',
  };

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _handledAuthSuccess) return;
      unawaited(_completeAuthAndClose(auth));
    });
  }

  Future<void> _completeAuthAndClose(AuthProvider authProvider) async {
    if (_handledAuthSuccess) return;
    await _onAuthSuccess(authProvider);
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  void dispose() {
    _authProvider?.removeListener(_onAuthChanged);
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _usernameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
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

  Future<void> _handleRegister() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isLoading || authProvider.isInAuthCooldown) return;
    FocusScope.of(context).unfocus();
    authProvider.clearError();
    setState(() {
      _submittedOnce = true;
      _inlineError = null;
      _emailServerError = null;
    });
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _submittingRegister = true);
    final bool success;
    try {
      success = await authProvider.register(
        _emailController.text.trim(),
        _usernameController.text.trim(),
        _passwordController.text,
      );
    } finally {
      if (mounted) setState(() => _submittingRegister = false);
    }

    if (!mounted) return;
    if (success) {
      await _completeAuthAndClose(authProvider);
    } else {
      final err = authProvider.errorMessage ??
          'Could not create your account. Please try again.';
      final lower = err.toLowerCase();
      final isEmailError = lower.contains('email') ||
          lower.contains('disposable') ||
          lower.contains('domain');
      setState(() {
        _inlineError = err;
        _emailServerError = isEmailError ? err : null;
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
      await _completeAuthAndClose(authProvider);
    } else if (authProvider.errorMessage != null) {
      setState(() => _inlineError = authProvider.errorMessage);
    }
  }

  String? _validateUsername(String? value, LanguageProvider lang) {
    final username = value?.trim() ?? '';
    if (username.isEmpty) return lang.tr('enter_username');
    if (username.length < 3) return lang.tr('username_too_short');
    if (username.length > 30) return lang.tr('username_too_long');
    return null;
  }

  String? _validateEmail(String? value, LanguageProvider lang) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return lang.tr('enter_email');
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return lang.tr('invalid_email');
    }
    final domain = email.split('@').last.toLowerCase();
    if (_blockedEmailDomains.contains(domain)) {
      return lang.tr('disposable_email_error');
    }
    return null;
  }

  String? _validatePassword(String? value, LanguageProvider lang) {
    if (value == null || value.isEmpty) return lang.tr('enter_password');
    if (value.length < 8) return lang.tr('password_too_short');
    return null;
  }

  String? _validateConfirmPassword(String? value, LanguageProvider lang) {
    if (value == null || value.isEmpty) return lang.tr('reenter_password');
    if (value != _passwordController.text) {
      return lang.tr('passwords_do_not_match');
    }
    return null;
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
    String? errorText,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      errorMaxLines: 2,
      prefixIcon: Icon(icon, color: Colors.pinkAccent),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: isDark
          ? colors.surface.withValues(alpha: 0.78)
          : Colors.white.withValues(alpha: 0.88),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: Colors.pinkAccent.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: Colors.pinkAccent.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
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
    final busy =
        authProvider.isLoading || _submittingRegister || _submittingGoogle;
    final blocked = busy || authProvider.isInAuthCooldown;
    final displayError = _inlineError ?? authProvider.errorMessage;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final webGoogleButton = buildWebGoogleSignInButton(
      isDark: isDark,
      disabled: blocked,
      isLoading: busy,
      isSignUp: true,
      disabledLabel: authProvider.isInAuthCooldown
          ? 'Wait ${authProvider.authCooldownRemainingSeconds}s'
          : lang.tr('continue_with_google'),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: welcomeSystemOverlayStyle(context),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: busy ? null : () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        ),
      ),
      body: WelcomeBackground(
        child: SafeArea(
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
                        const Center(
                          child: PulsingHeartLogo(),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          lang.tr('create_account_title'),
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
                          lang.tr('register_subtitle'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 30),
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
                          controller: _usernameController,
                          focusNode: _usernameFocus,
                          textInputAction: TextInputAction.next,
                          onFieldSubmitted: (_) => _emailFocus.requestFocus(),
                          autofillHints: const [AutofillHints.newUsername],
                          autocorrect: false,
                          style: TextStyle(color: colors.onSurface),
                          decoration: _fieldDecoration(
                            label: lang.tr('username'),
                            hint: lang.tr('username_hint'),
                            icon: Icons.person_outline_rounded,
                          ),
                          validator: (v) => _validateUsername(v, lang),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _emailController,
                          focusNode: _emailFocus,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          style: TextStyle(color: colors.onSurface),
                          onChanged: (_) {
                            if (_emailServerError != null) {
                              setState(() => _emailServerError = null);
                            }
                          },
                          decoration: _fieldDecoration(
                            label: lang.tr('email'),
                            hint: 'you@gmail.com',
                            icon: Icons.mail_outline_rounded,
                            errorText: _emailServerError,
                          ),
                          validator: (v) => _validateEmail(v, lang),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          obscureText: !_passwordVisible,
                          textInputAction: TextInputAction.next,
                          onFieldSubmitted: (_) => _confirmFocus.requestFocus(),
                          autofillHints: const [AutofillHints.newPassword],
                          enableSuggestions: false,
                          autocorrect: false,
                          style: TextStyle(color: colors.onSurface),
                          decoration: _fieldDecoration(
                            label: lang.tr('password'),
                            hint: lang.tr('password_min_hint'),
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
                          validator: (v) => _validatePassword(v, lang),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _confirmPasswordController,
                          focusNode: _confirmFocus,
                          obscureText: !_confirmPasswordVisible,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.newPassword],
                          enableSuggestions: false,
                          autocorrect: false,
                          style: TextStyle(color: colors.onSurface),
                          onFieldSubmitted: (_) {
                            if (!blocked) _handleRegister();
                          },
                          decoration: _fieldDecoration(
                            label: lang.tr('confirm_password'),
                            hint: lang.tr('reenter_password'),
                            icon: Icons.lock_reset_rounded,
                            suffixIcon: IconButton(
                              tooltip: _confirmPasswordVisible
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: () => setState(
                                () => _confirmPasswordVisible =
                                    !_confirmPasswordVisible,
                              ),
                              icon: Icon(
                                _confirmPasswordVisible
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                          validator: (v) => _validateConfirmPassword(v, lang),
                        ),
                        const SizedBox(height: 26),
                        SizedBox(
                          height: 54,
                          child: FilledButton(
                            onPressed: blocked ? null : _handleRegister,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.pinkAccent,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor:
                                  Colors.pinkAccent.withValues(alpha: 0.55),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: _submittingRegister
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
                                        : lang.tr('create_account'),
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
                                  backgroundColor: isDark
                                      ? colors.surface.withValues(alpha: 0.78)
                                      : Colors.white.withValues(alpha: 0.88),
                                  side: BorderSide(
                                    color: Colors.pinkAccent.withValues(
                                      alpha: isDark ? 0.35 : 0.25,
                                    ),
                                  ),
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
                        Text(
                          lang.tr('register_terms_note'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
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
