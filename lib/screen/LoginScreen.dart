import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../provider/LanguageProvider.dart';
import '../service/AccountManager.dart';
import '../service/CallKitService.dart';
import '../util/GoogleGLogo.dart';
import '../util/PwaInstallHelper.dart';
import '../util/WelcomeBackground.dart';
import '../util/google_sign_in_button.dart';
import 'RegisterScreen.dart';

class LoginScreen extends StatefulWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;
  final bool isAddingAccount;

  const LoginScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
    this.isAddingAccount = false,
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

  /// Local state override for the 2-mode view toggle.
  /// `null` means auto-determine mode based on savedAccounts count & isAddingAccount.
  bool? _showPasswordFormOverride;

  String? _loggingInAccountId;
  AuthProvider? _authProvider;
  String? _inlineError;

  bool get _showPasswordForm {
    if (_showPasswordFormOverride != null) {
      return _showPasswordFormOverride!;
    }
    final savedCount = _authProvider?.savedAccounts.length ?? 0;
    if (widget.isAddingAccount || savedCount == 0) {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _authProvider = context.read<AuthProvider>()..addListener(_onAuthChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _authProvider?.clearError();
      _authProvider?.loadSavedAccounts();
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

  void _handleBackPress(AuthProvider authProvider, LanguageProvider lang) {
    if (_showPasswordFormOverride == true &&
        authProvider.savedAccounts.isNotEmpty &&
        !widget.isAddingAccount) {
      setState(() {
        _showPasswordFormOverride = false;
        _inlineError = null;
      });
      return;
    }
    if (widget.isAddingAccount || Navigator.canPop(context)) {
      Navigator.maybePop(context);
    } else {
      lang.reopenWelcome();
    }
  }

  Future<void> _onAuthSuccess(AuthProvider authProvider) async {
    if (_handledAuthSuccess) return;
    _handledAuthSuccess = true;
    TextInput.finishAutofillContext();
    final conversationProvider = context.read<ConversationProvider>();
    conversationProvider.initSocket(authProvider);
    CallKitService.requestPermissions();
    authProvider.syncPushTokens();

    if (widget.isAddingAccount && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: Colors.pinkAccent),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: isDark
          ? colors.surface.withValues(alpha: 0.78)
          : Colors.white.withValues(alpha: 0.88),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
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

  // ── Mode A: Saved Accounts View ────────────────────────────────────────────
  Widget _buildSavedAccountsView(
    BuildContext context,
    AuthProvider authProvider,
    LanguageProvider lang,
  ) {
    final accounts = authProvider.savedAccounts;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: isDark
                ? colors.surface.withValues(alpha: 0.78)
                : Colors.white.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.pinkAccent.withValues(alpha: isDark ? 0.35 : 0.25),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.pinkAccent.withValues(alpha: isDark ? 0.12 : 0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              for (int i = 0; i < accounts.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 64,
                    endIndent: 16,
                    color: colors.outlineVariant.withValues(alpha: 0.3),
                  ),
                _buildSavedAccountTile(context, authProvider, accounts[i], lang),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Action 1: Log into another account (Mode B)
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _showPasswordFormOverride = true;
                _inlineError = null;
              });
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.pinkAccent,
              backgroundColor: isDark
                  ? colors.surface.withValues(alpha: 0.6)
                  : Colors.white.withValues(alpha: 0.8),
              side: BorderSide(
                color: Colors.pinkAccent.withValues(alpha: 0.35),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.login_rounded, size: 20),
            label: Text(
              lang.tr('log_into_another_account'),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Action 2: Create new account
        TextButton(
          onPressed: () async {
            authProvider.clearError();
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RegisterScreen(
                  onThemeChanged: widget.onThemeChanged,
                  currentThemeMode: widget.currentThemeMode,
                  isAddingAccount: widget.isAddingAccount,
                ),
              ),
            );
            if (mounted && !authProvider.isAuthenticated) {
              authProvider.clearError();
            }
          },
          style: TextButton.styleFrom(
            foregroundColor: colors.onSurfaceVariant,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                lang.tr('dont_have_account'),
                style: TextStyle(color: colors.onSurfaceVariant, height: 1.35),
              ),
              const SizedBox(width: 4),
              Text(
                lang.tr('create_account'),
                style: const TextStyle(
                  color: Colors.pinkAccent,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSavedAccountTile(
    BuildContext context,
    AuthProvider authProvider,
    SavedAccount account,
    LanguageProvider lang,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isLoggingInThis = _loggingInAccountId == account.userId;
    final name = account.displayName;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: Colors.pinkAccent.withValues(alpha: 0.15),
        child: account.profileImageUrl != null && account.profileImageUrl!.trim().isNotEmpty
            ? ClipOval(
                child: Image.network(
                  resolveFileUrl(account.profileImageUrl!.trim()),
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Text(
                    initial,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.pinkAccent,
                    ),
                  ),
                ),
              )
            : Text(
                initial,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.pinkAccent,
                ),
              ),
      ),
      title: Text(
        name,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.3),
      ),
      subtitle: Text(
        '@${account.username.isNotEmpty ? account.username : account.email}',
        style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant, height: 1.35),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLoggingInThis)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.pinkAccent,
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              color: colors.onSurfaceVariant,
              tooltip: lang.tr('remove'),
              onPressed: () async {
                await authProvider.removeSavedAccount(account.userId);
                if (authProvider.savedAccounts.isEmpty && mounted) {
                  setState(() {
                    _showPasswordFormOverride = true;
                  });
                }
              },
            ),
        ],
      ),
      onTap: isLoggingInThis
          ? null
          : () async {
              setState(() => _loggingInAccountId = account.userId);
              final result =
                  await authProvider.loginWithSavedAccount(account.userId);
              if (!mounted) return;
              setState(() => _loggingInAccountId = null);

              if (result.success) {
                await _onAuthSuccess(authProvider);
              } else {
                if (result.emailOrUsername != null &&
                    result.emailOrUsername!.isNotEmpty) {
                  _emailController.text = result.emailOrUsername!;
                  _passwordFocus.requestFocus();
                }
                setState(() {
                  _showPasswordFormOverride = true;
                  _inlineError = result.error ??
                      'Session expired for ${account.username}. Please enter password.';
                });
              }
            },
    );
  }

  // ── Mode B: Standard Password Form View ────────────────────────────────────
  Widget _buildPasswordFormView(
    BuildContext context,
    AuthProvider authProvider,
    LanguageProvider lang,
    bool busy,
    bool blocked,
    Widget? webGoogleButton,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        const SizedBox(height: 14),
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
              tooltip: _passwordVisible ? 'Hide password' : 'Show password',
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
          validator: (value) =>
              value == null || value.isEmpty ? lang.tr('enter_password') : null,
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 52,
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
                      height: 1.35,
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
          height: 50,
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
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const GoogleGLogo(size: 20),
                          const SizedBox(width: 10),
                          Text(
                            lang.tr('continue_with_google'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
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
              style: TextStyle(color: colors.onSurfaceVariant, height: 1.35),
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
                              onThemeChanged: widget.onThemeChanged,
                              currentThemeMode: widget.currentThemeMode,
                              isAddingAccount: widget.isAddingAccount,
                            ),
                          ),
                        );
                        if (mounted && !authProvider.isAuthenticated) {
                          authProvider.clearError();
                        }
                      },
              style: TextButton.styleFrom(
                foregroundColor: Colors.pinkAccent,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Text(
                lang.tr('create_account'),
                style: const TextStyle(fontWeight: FontWeight.w700, height: 1.35),
              ),
            ),
          ],
        ),
      ],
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

    final canPopCustom = _showPasswordFormOverride == true &&
        authProvider.savedAccounts.isNotEmpty &&
        !widget.isAddingAccount;

    final webGoogleButton = buildWebGoogleSignInButton(
      isDark: isDark,
      disabled: blocked,
      isLoading: busy,
      isSignUp: false,
      disabledLabel: authProvider.isInAuthCooldown
          ? 'Wait ${authProvider.authCooldownRemainingSeconds}s'
          : lang.tr('continue_with_google'),
    );

    return PopScope(
      canPop: !canPopCustom,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBackPress(authProvider, lang);
      },
      child: Scaffold(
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
            onPressed: busy ? null : () => _handleBackPress(authProvider, lang),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          ),
        ),
        body: WelcomeBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: AutofillGroup(
                    child: Form(
                      key: _formKey,
                      autovalidateMode: _submittedOnce
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(
                            child: PulsingHeartLogo(),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            widget.isAddingAccount
                                ? lang.tr('add_another_account_title')
                                : lang.tr('welcome_back'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.pinkAccent,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.isAddingAccount
                                ? lang.tr('add_account_subtitle')
                                : (_showPasswordForm
                                    ? lang.tr('sign_in_subtitle')
                                    : lang.tr('select_saved_account_hint')),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.4,
                                ),
                          ),
                          const SizedBox(height: 24),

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
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Render Mutual Exclusion View
                          if (!_showPasswordForm)
                            _buildSavedAccountsView(context, authProvider, lang)
                          else
                            _buildPasswordFormView(
                              context,
                              authProvider,
                              lang,
                              busy,
                              blocked,
                              webGoogleButton,
                            ),

                          const SizedBox(height: 12),
                          const PwaInstallBanner(asCard: true),
                        ],
                      ),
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
