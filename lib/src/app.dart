// ============================================================
// app.dart  —  part of liquid_logistics main library
// Auto-extracted from main_v23_8.dart (original lines 6611-6813)
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF6FAFF),
      statusBarIconBrightness: Brightness.dark));
  // Initialize Firebase - requires google-services.json (Android) / GoogleService-Info.plist (iOS)
  try {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
    // App Check: blocks stolen API keys from being used outside this real app.
    // Test builds (flutter run in debug) can't pass Play Integrity, so they
    // use App Check's debug provider (its token prints in the debug log).
    await FirebaseAppCheck.instance.activate(
      androidProvider:
          kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
    );
    await FirebaseService.init();
    debugPrint('OK Firebase ready - cloud sync active');
    // FCM: request notification permissions and subscribe to topics
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    await messaging.subscribeToTopic('all_users');
    // Handle FCM messages when app is in foreground
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('FCM foreground: ${message.notification?.title}');
      // In-app banners come from the broadcasts / notifications listeners
      // in _MainShellState.
    });
    // A push tapped in the phone's tray opens the screen it points to
    // (app in background, or started by the tap).
    FirebaseMessaging.onMessageOpenedApp
        .listen((m) => NavGatiRoutes.fromPush(m.data));
    final firstPush = await messaging.getInitialMessage();
    if (firstPush != null) NavGatiRoutes.fromPush(firstPush.data);
    // The push token is saved to the account by NavGatiLink.start()
    // (after sign-in) so the console can send targeted notifications.
    // App errors go to the console's "App insights".
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      prevOnError?.call(details);
      NavGatiLink.reportError(details.exception, details.stack, 'flutter')
          .ignore();
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      NavGatiLink.reportError(error, stack, 'platform').ignore();
      return true;
    };
  } catch (e) {
    debugPrint(
        'Warning Firebase not configured - using local storage only: $e');
  }
  // Restore saved language preference
  final prefs = await SharedPreferences.getInstance();
  final savedLang = prefs.getString('rm_language') ?? 'en';
  final localeMap = {
    'en': const Locale('en'),
    'hi': const Locale('hi'),
    'gu': const Locale('gu'),
    'pa': const Locale('pa'),
    'mr': const Locale('mr'),
    'ta': const Locale('ta'),
    'te': const Locale('te'),
    'kn': const Locale('kn'),
    'bn': const Locale('bn'),
  };
  appLocale.value = localeMap[savedLang] ?? const Locale('en');
  // Screen translations (Bhashini, from RouteMaster Admin › App languages).
  await AppI18n.init();
  runApp(const ProviderScope(child: RouteMasterApp()));
}

// Global language notifier — language change rebuilds the whole app
final ValueNotifier<Locale> appLocale = ValueNotifier(const Locale('en'));

class RouteMasterApp extends ConsumerWidget {
  const RouteMasterApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeTheme = ref.watch(appThemeProvider);
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocale,
      builder: (_, locale, __) => MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('en'),
          Locale('hi'),
          Locale('gu'),
          Locale('pa'),
          Locale('mr'),
          Locale('ta'),
          Locale('te'),
          Locale('kn'),
          Locale('bn'),
        ],
        title: 'NavGati',
        theme: ThemeHelper.materialTheme(AppThemeType.light),
        darkTheme: ThemeHelper.materialTheme(AppThemeType.dark),
        themeMode: ThemeHelper.themeMode(activeTheme),
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: ThemeHelper.systemOverlayFor(activeTheme),
          child: AppI18nScope(child: child ?? const SizedBox.shrink()),
        ),
        home: const SplashScreen(),
        debugShowCheckedModeBanner: false,
      ), // MaterialApp
    ); // ValueListenableBuilder
  }
}

// ================================================================
// SPLASH
// ================================================================
