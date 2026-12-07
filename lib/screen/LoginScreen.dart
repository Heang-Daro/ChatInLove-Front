import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../provider/LanguageProvider.dart';
import '../service/CallKitService.dart';
import '../util/LanguagePicker.dart';
import '../util/PwaInstallHelper.dart';

class LoginScreen extends StatefulWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;
  final bool initialRegisterMode;

  const LoginScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
    this.initialRegisterMode = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late bool _isRegisterMode = widget.initialRegisterMode;
  bool _passwordVisible = false;
  bool _submittedOnce = false;
  String? _inlineError;
  String? _emailServerError;

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _switchMode(bool registerMode) {
    if (_isRegisterMode == registerMode) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isRegisterMode = registerMode;
      _submittedOnce = false;
      _inlineError = null;
      _emailServerError = null;
    });
  }

  Future<void> _onAuthSuccess(AuthProvider authProvider) async {
    TextInput.finishAutofillContext();
    final conversationProvider = context.read<ConversationProvider>();
    conversationProvider.initSocket(authProvider);
    CallKitService.requestPermissions();
    authProvider.syncPushTokens();
  }

  Future<void> _handleSubmit() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isLoading || authProvider.isInAuthCooldown) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submittedOnce = true;
      _inlineError = null;
      _emailServerError = null;
    });
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    final bool success;
    if (_isRegisterMode) {
      success = await authProvider.register(
        email,
        _usernameController.text.trim(),
        password,
      );
    } else {
      success = await authProvider.login(email, password);
    }

    if (!mounted) return;
    if (success) {
      await _onAuthSuccess(authProvider);
    } else {
      final err = authProvider.errorMessage ??
          (_isRegisterMode
              ? 'Could not create your account. Please try again.'
              : 'Login failed. Please check your email and password.');
      final lower = err.toLowerCase();
      final isEmailError = _isRegisterMode &&
          (lower.contains('email') ||
              lower.contains('disposable') ||
              lower.contains('domain'));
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
    setState(() => _inlineError = null);
    final success = await authProvider.loginWithGoogle();

    if (!mounted) return;
    if (success) {
      await _onAuthSuccess(authProvider);
    } else if (authProvider.errorMessage != null) {
      setState(() => _inlineError = authProvider.errorMessage);
    }
  }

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

  String? _validateUsername(String? value) {
    if (!_isRegisterMode) return null;
    final username = value?.trim() ?? '';
    if (username.isEmpty) return 'Choose a username';
    if (username.length < 3) return 'Use at least 3 characters';
    if (username.length > 30) return 'Use 30 characters or fewer';
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email address';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'Enter a valid email address';
    }
    if (_isRegisterMode) {
      final domain = email.split('@').last.toLowerCase();
      if (_blockedEmailDomains.contains(domain)) {
        return 'Please use a real email address (disposable/test domains are blocked)';
      }
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final pwd = value ?? '';
    if (pwd.isEmpty) return 'Enter your password';
    if (_isRegisterMode && pwd.length < 8) {
      return 'Use at least 8 characters';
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
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      prefixIcon: Icon(icon, color: Colors.pinkAccent),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.35),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.pinkAccent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.error, width: 1.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final lang = context.watch<LanguageProvider>();
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  autovalidateMode: _submittedOnce
                      ? AutovalidateMode.onUserInteraction
                      : AutovalidateMode.disabled,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.pinkAccent.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              size: 24,
                              color: Colors.pinkAccent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'In Love',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Colors.pinkAccent,
                            ),
                          ),
                          const Spacer(),
                          const LanguageSelectorButton(),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Text(
                        _isRegisterMode
                            ? lang.tr('create_account_title')
                            : lang.tr('welcome_back'),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isRegisterMode
                            ? lang.tr('register_subtitle')
                            : lang.tr('sign_in_subtitle'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ModeTabButton(
                                label: lang.tr('sign_in'),
                                selected: !_isRegisterMode,
                                onTap: authProvider.isLoading
                                    ? null
                                    : () => _switchMode(false),
                              ),
                            ),
                            Expanded(
                              child: _ModeTabButton(
                                label: lang.tr('create_account'),
                                selected: _isRegisterMode,
                                onTap: authProvider.isLoading
                                    ? null
                                    : () => _switchMode(true),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed:
                              (authProvider.isLoading || authProvider.isInAuthCooldown)
                                  ? null
                                  : _handleGoogleSignIn,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.onSurface,
                            side: BorderSide(color: colors.outlineVariant),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(
                            Icons.g_mobiledata_rounded,
                            size: 28,
                            color: Colors.pinkAccent,
                          ),
                          label: Text(
                            lang.tr('continue_with_google'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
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
                      if (_inlineError != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colors.errorContainer.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(12),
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
                                  _inlineError!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_isRegisterMode) ...[
                        TextFormField(
                          controller: _usernameController,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.newUsername],
                          autocorrect: false,
                          style: TextStyle(color: colors.onSurface),
                          decoration: _fieldDecoration(
                            label: lang.tr('username'),
                            hint: 'my_name',
                            icon: Icons.person_outline_rounded,
                          ),
                          validator: _validateUsername,
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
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
                        validator: _validateEmail,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: !_passwordVisible,
                        textInputAction: TextInputAction.done,
                        autofillHints: [
                          _isRegisterMode
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        enableSuggestions: false,
                        autocorrect: false,
                        style: TextStyle(color: colors.onSurface),
                        onFieldSubmitted: (_) {
                          if (!authProvider.isLoading) _handleSubmit();
                        },
                        decoration: _fieldDecoration(
                          label: lang.tr('password'),
                          hint: _isRegisterMode ? 'At least 8 characters' : '••••••••',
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
                        validator: _validatePassword,
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed:
                              (authProvider.isLoading || authProvider.isInAuthCooldown)
                                  ? null
                                  : _handleSubmit,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.pinkAccent,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                Colors.pinkAccent.withValues(alpha: 0.55),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: authProvider.isLoading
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
                                      : (_isRegisterMode
                                          ? lang.tr('create_account')
                                          : lang.tr('sign_in')),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 18),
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

class _ModeTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.pinkAccent : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
