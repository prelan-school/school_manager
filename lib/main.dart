import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'app/app_theme.dart';
import 'app/router.dart';
import 'core/services/admin_ai_service.dart';
import 'core/widgets/blocking_lottie_overlay.dart';
import 'features/auth/data/firebase_auth_repository.dart';
import 'firebase_options.dart';

const String _recaptchaSiteKey = String.fromEnvironment(
  'RECAPTCHA_SITE_KEY',
  defaultValue: '6Lf8aFMuAAAAAJaWDKk2bKZbqIsL8vSgT0Hj9YDD',
);

bool _isValidOptions(FirebaseOptions options) {
  return options.apiKey.trim().isNotEmpty &&
      options.appId.trim().isNotEmpty &&
      options.projectId.trim().isNotEmpty &&
      options.messagingSenderId.trim().isNotEmpty &&
      !options.apiKey.startsWith('REPLACE_');
}

Future<bool> initializeScholaFirebase() async {
  try {
    if (Firebase.apps.isNotEmpty) {
      return true;
    }

    try {
      final configured = DefaultFirebaseOptions.currentPlatform;
      if (_isValidOptions(configured)) {
        await Firebase.initializeApp(options: configured);
        return true;
      }
    } catch (_) {
      // Fallback to Firebase Hosting auto-config below on Web.
    }

    if (kIsWeb) {
      try {
        final uri = Uri.base.resolve('/__/firebase/init.json');
        final response = await http
            .get(uri)
            .timeout(const Duration(seconds: 5));
        if (response.statusCode == 200 &&
            response.body.trimLeft().startsWith('{')) {
          final jsonMap = jsonDecode(response.body);
          if (jsonMap is Map<String, dynamic>) {
            final apiKey = (jsonMap['apiKey'] as String? ?? '').trim();
            final appId = (jsonMap['appId'] as String? ?? '').trim();
            final messagingSenderId =
                (jsonMap['messagingSenderId'] as String? ?? '').trim();
            final projectId = (jsonMap['projectId'] as String? ?? '').trim();
            final authDomain = (jsonMap['authDomain'] as String? ?? '').trim();
            final storageBucket = (jsonMap['storageBucket'] as String? ?? '')
                .trim();

            if (apiKey.isNotEmpty &&
                appId.isNotEmpty &&
                messagingSenderId.isNotEmpty &&
                projectId.isNotEmpty) {
              await Firebase.initializeApp(
                options: FirebaseOptions(
                  apiKey: apiKey,
                  appId: appId,
                  messagingSenderId: messagingSenderId,
                  projectId: projectId,
                  authDomain: authDomain.isEmpty
                      ? '$projectId.firebaseapp.com'
                      : authDomain,
                  storageBucket: storageBucket.isEmpty ? null : storageBucket,
                ),
              );

              return true;
            }
          }
        }
      } catch (_) {
        // Not running on Firebase Hosting; user can connect via Login dialog or flutterfire configure.
      }
    }
  } catch (_) {
    return false;
  }
  return Firebase.apps.isNotEmpty;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final firebaseInitialized = await initializeScholaFirebase();

  if (firebaseInitialized) {
    final auth = FirebaseAuth.instance;
    if (kIsWeb) {
      try {
        await auth.setPersistence(Persistence.LOCAL);
      } catch (_) {
        // Ignore persistence restriction in private/restricted browsers.
      }
    }
    try {
      await auth.authStateChanges().first.timeout(const Duration(seconds: 2));
    } catch (_) {
      // Proceed cleanly even if IndexedDB/Auth takes longer or browser is offline.
    }

    try {
      firestoreForDatabase(
        DefaultFirebaseOptions.defaultFirestoreDatabaseId,
      ).settings = const Settings(
        persistenceEnabled: true,
      );
    } catch (_) {
      // Ignore IndexedDB persistence errors in multi-tab/incognito browsers so Auth stays active.
    }

    final isLocalWeb =
        kIsWeb &&
        (kDebugMode ||
            Uri.base.host == 'localhost' ||
            Uri.base.host == '127.0.0.1');
    if (!kIsWeb || _recaptchaSiteKey.isNotEmpty || isLocalWeb) {
      try {
        await FirebaseAppCheck.instance.activate(
          webProvider: ReCaptchaEnterpriseProvider(
            _recaptchaSiteKey.isNotEmpty
                ? _recaptchaSiteKey
                : 'debug-recaptcha-placeholder',
          ),
          androidProvider: kDebugMode
              ? AndroidProvider.debug
              : AndroidProvider.playIntegrity,
        );
        AdminAiService.setAppCheckActivated(true);
        // Only trigger eager token fetch on localhost so the debug token UUID
        // logs in DevTools immediately without burning production attestation
        // calls (or caching a 24h initial-throttle) on every page load.
        if (isLocalWeb) {
          unawaited(
            FirebaseAppCheck.instance
                .getToken(false)
                .then<String?>(
                  (v) => v,
                  onError: (Object error, StackTrace stackTrace) => null,
                ),
          );
        }
      } catch (_) {
        // Keep app startup resilient if App Check cannot activate in restricted browsers.
      }
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        firebaseInitialReadyProvider.overrideWithValue(firebaseInitialized),
      ],
      child: const ScholaEcsApp(),
    ),
  );
}

class ScholaEcsApp extends ConsumerWidget {
  const ScholaEcsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routerDelegate = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'School Portal',
      debugShowCheckedModeBanner: false,
      theme: ScholaTheme.light(),
      darkTheme: ScholaTheme.dark(),
      themeMode: themeMode,
      routerDelegate: routerDelegate,
      routeInformationParser: const PortalRouteInformationParser(),
      backButtonDispatcher: RootBackButtonDispatcher(),
      builder: (context, child) =>
          ScholaBlockingOverlay(child: child ?? const SizedBox.shrink()),
    );
  }
}
