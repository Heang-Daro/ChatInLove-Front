import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_sign_in_web/web_only.dart' as web_only;
import 'package:provider/provider.dart';

import '../provider/AuthProvider.dart';
import 'GoogleGLogo.dart';

/// Builds the official Google Identity Services button on Web.
Widget? buildWebGoogleSignInButton({
  required bool isDark,
  bool disabled = false,
  bool isLoading = false,
  bool isSignUp = false,
  String? disabledLabel,
}) {
  return _WebGoogleSignInButton(
    isDark: isDark,
    disabled: disabled,
    isLoading: isLoading,
    isSignUp: isSignUp,
    disabledLabel: disabledLabel,
  );
}

class _WebGoogleSignInButton extends StatefulWidget {
  final bool isDark;
  final bool disabled;
  final bool isLoading;
  final bool isSignUp;
  final String? disabledLabel;

  const _WebGoogleSignInButton({
    required this.isDark,
    required this.disabled,
    required this.isLoading,
    required this.isSignUp,
    this.disabledLabel,
  });

  @override
  State<_WebGoogleSignInButton> createState() => _WebGoogleSignInButtonState();
}

class _WebGoogleSignInButtonState extends State<_WebGoogleSignInButton> {
  late Future<void> _initFuture;
  web_only.GSIButtonConfiguration? _cachedConfig;
  double? _cachedWidth;
  bool? _cachedDark;
  bool? _cachedSignUp;

  @override
  void initState() {
    super.initState();
    _initFuture = context.read<AuthProvider>().ensureGoogleSignInInitialized();
  }

  void _retryInit() {
    setState(() {
      _initFuture =
          context.read<AuthProvider>().ensureGoogleSignInInitialized();
    });
  }

  web_only.GSIButtonConfiguration _configFor(double width) {
    final existing = _cachedConfig;
    if (existing != null &&
        _cachedWidth == width &&
        _cachedDark == widget.isDark &&
        _cachedSignUp == widget.isSignUp) {
      return existing;
    }

    final config = web_only.GSIButtonConfiguration(
      type: web_only.GSIButtonType.standard,
      theme: widget.isDark
          ? web_only.GSIButtonTheme.filledBlack
          : web_only.GSIButtonTheme.outline,
      size: web_only.GSIButtonSize.large,
      text: widget.isSignUp
          ? web_only.GSIButtonText.signupWith
          : web_only.GSIButtonText.continueWith,
      shape: web_only.GSIButtonShape.pill,
      logoAlignment: web_only.GSIButtonLogoAlignment.center,
      minimumWidth: width,
    );
    _cachedConfig = config;
    _cachedWidth = width;
    _cachedDark = widget.isDark;
    _cachedSignUp = widget.isSignUp;
    return config;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (widget.disabled || widget.isLoading) {
      return OutlinedButton(
        onPressed: null,
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: widget.isLoading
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
                    widget.disabledLabel ?? 'Continue with Google',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      );
    }

    return FutureBuilder<void>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return OutlinedButton.icon(
            onPressed: _retryInit,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.onSurface,
              side: BorderSide(color: colors.outlineVariant),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry Google Sign-In'),
          );
        }

        if (snapshot.connectionState != ConnectionState.done) {
          return Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Colors.pinkAccent,
              ),
            ),
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 360.0;
            final buttonWidth = math.min(
              400.0,
              math.max(200.0, maxWidth.floorToDouble()),
            );

            return Center(
              child: SizedBox(
                width: buttonWidth,
                height: 44,
                child: web_only.renderButton(
                  configuration: _configFor(buttonWidth),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
