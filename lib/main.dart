import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:love_in_chat/config/firebase_web_config.dart';
import 'package:love_in_chat/data/database/app_database.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/screen/HomeScreen.dart';
import 'package:love_in_chat/screen/LoginScreen.dart';
import 'package:love_in_chat/screen/SharedProfileScreen.dart';
import 'package:love_in_chat/screen/SplashScreen.dart';
import 'package:love_in_chat/screen/WelcomeLanguageScreen.dart';
import 'package:love_in_chat/screen/call/PiPCallView.dart';
import 'package:love_in_chat/service/CacheService.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/ChatAppearanceService.dart';
import 'package:love_in_chat/service/DeepLinkService.dart';
import 'package:love_in_chat/service/NotificationService.dart';
import 'package:love_in_chat/widget/pwa_onboarding_overlay.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kThemeModePrefKey = 'app_theme_mode';

ThemeMode _parseThemeMode(String? raw) {
  switch (raw) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    case 'system':
    default:
      return ThemeMode.system;
  }
}

void main() async {
  // ថែទាំការผูก Binding ឱ្យបានត្រឹមត្រូវ
  WidgetsFlutterBinding.ensureInitialized();

  // ផ្ទៀងផ្ទាត់ និង Initialize Firebase ឱ្យបានម៉ត់ចត់
  try {
    if (kIsWeb) {
      await Firebase.initializeApp(options: firebaseWebOptions);
    } else {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    }
    debugPrint('[Firebase] Initialized successfully in main.');
  } catch (e) {
    debugPrint('[Firebase] Initialization error: $e');
  }

  final deepLinkService = DeepLinkService();
  // ដំណើរការ Services ផ្សេងៗស្របគ្នា (Concurrent Initialization)
  await Future.wait([
    NotificationService.initialize(),
    CacheService.init(),
    ChatAppearanceService.initialize(),
    deepLinkService.initialize(),
  ]);

  debugPrint('APP STARTED & ALL SERVICES INITIALIZED SUCCESSFULLY');

  ThemeMode initialThemeMode = ThemeMode.system;
  try {
    final prefs = await SharedPreferences.getInstance();
    initialThemeMode = _parseThemeMode(prefs.getString(_kThemeModePrefKey));
  } catch (_) {}

  final database = AppDatabase();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProxyProvider<AuthProvider, ConversationProvider>(
          create: (_) => ConversationProvider(),
          update: (_, auth, convos) {
            final instance = convos ?? ConversationProvider();
            instance.syncAuthSession(auth);
            return instance;
          },
        ),
        ChangeNotifierProvider.value(value: deepLinkService),
        Provider<AppDatabase>.value(value: database),
        ProxyProvider<AuthProvider, ChatRepository>(
          create: (context) {
            final auth = context.read<AuthProvider>();
            final repo = ChatRepository(db: database, auth: auth);
            unawaited(repo.syncUserScope(auth.currentUserId));
            return repo;
          },
          update: (_, auth, previous) {
            final repo = previous ?? ChatRepository(db: database, auth: auth);
            unawaited(repo.syncUserScope(auth.currentUserId));
            return repo;
          },
          dispose: (context, repository) => repository.stopListening(),
        ),
      ],
      child: MyApp(initialThemeMode: initialThemeMode),
    ),
  );
}

class MyApp extends StatefulWidget {
  final ThemeMode initialThemeMode;

  const MyApp({
    super.key,
    this.initialThemeMode = ThemeMode.system,
  });

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late ThemeMode _themeMode = widget.initialThemeMode;

  Future<void> _setThemeMode(ThemeMode mode) async {
    if (_themeMode != mode) {
      setState(() => _themeMode = mode);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kThemeModePrefKey, mode.name);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final languageProvider = context.watch<LanguageProvider>();
    return MaterialApp(
      navigatorKey: navigatorKey, // ប្រាកដថា CallKitService មាន navigatorKey នេះ
      title: 'In Love',
      locale: languageProvider.locale,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        return RootPipCallHost(child: child);
      },
      themeMode: _themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.pink,
          primary: Colors.pinkAccent,
          secondary: Colors.pink.shade300,
        ),
        useMaterial3: true,
        navigationBarTheme: NavigationBarThemeData(
          indicatorColor: Colors.pink.shade100,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const TextStyle(color: Colors.pinkAccent, fontWeight: FontWeight.bold);
            }
            return const TextStyle(color: Colors.grey);
          }),
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: Brightness.dark,
          primary: Colors.pinkAccent,
        ),
        useMaterial3: true,
        navigationBarTheme: NavigationBarThemeData(
          indicatorColor: Colors.pink.shade900,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const TextStyle(color: Colors.pinkAccent, fontWeight: FontWeight.bold);
            }
            return const TextStyle(color: Colors.grey);
          }),
        ),
      ),
      home: _AppRootGate(
        onThemeChanged: _setThemeMode,
        currentThemeMode: _themeMode,
      ),
    );
  }
}

class _AppRootGate extends StatefulWidget {
  final ValueChanged<ThemeMode> onThemeChanged;
  final ThemeMode currentThemeMode;

  const _AppRootGate({
    required this.onThemeChanged,
    required this.currentThemeMode,
  });

  @override
  State<_AppRootGate> createState() => _AppRootGateState();
}

class _AppRootGateState extends State<_AppRootGate> {
  bool _minSplashDone = false;
  String? _syncedDeviceUserId;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _minSplashDone = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer3<AuthProvider, DeepLinkService, LanguageProvider>(
      builder: (context, authProvider, deepLink, langProvider, child) {
        final showSplash = !authProvider.isInitialized ||
            !langProvider.isInitialized ||
            !_minSplashDone;

        Widget target;
        if (showSplash) {
          target = const AnimatedSplashScreen(key: ValueKey('splash'));
        } else if (authProvider.isAuthenticated) {
          final activeUserId = authProvider.currentUserId?.trim() ?? '';
          if (_syncedDeviceUserId != activeUserId) {
            _syncedDeviceUserId = activeUserId;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              authProvider.syncCurrentDevice();
            });
          }
          final pendingToken = deepLink.consumePendingRedirectShareToken() ??
              deepLink.consumePendingAuthenticatedShareToken();
          if (pendingToken != null && pendingToken.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              navigatorKey.currentState?.push(
                MaterialPageRoute(
                  builder: (_) => SharedProfileScreen(shareToken: pendingToken),
                ),
              );
            });
          }
          target = HomeScreen(
            key: ValueKey('home-${authProvider.currentUserId ?? ''}'),
            onThemeChanged: widget.onThemeChanged,
            currentThemeMode: widget.currentThemeMode,
          );
        } else {
          _syncedDeviceUserId = null;
          final guestToken = deepLink.activeGuestShareToken;
          if (guestToken != null && guestToken.isNotEmpty) {
            target = SharedProfileScreen(
              key: ValueKey('shared-$guestToken'),
              shareToken: guestToken,
              onRequireLogin: () => deepLink.requestLoginForProfile(guestToken),
              onBackToSignIn: () => deepLink.dismissGuestProfile(),
            );
          } else if (!langProvider.hasCompletedWelcome) {
            target = WelcomeLanguageScreen(
              key: const ValueKey('welcome-language'),
              onNext: langProvider.completeWelcome,
            );
          } else {
            target = LoginScreen(
              key: const ValueKey('login'),
              onThemeChanged: widget.onThemeChanged,
              currentThemeMode: widget.currentThemeMode,
            );
          }
        }

        return PwaOnboardingOverlay(
          enabled: kIsWeb && !showSplash,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 480),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) =>
                FadeTransition(opacity: anim, child: child),
            child: target,
          ),
        );
      },
    );
  }
}