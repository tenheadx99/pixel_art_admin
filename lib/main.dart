import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/shell_screen.dart';
import 'services/admin_auth_service.dart';
import 'services/catalog_service.dart';
import 'services/category_service.dart';
import 'services/config_service.dart';
import 'services/home_layout_service.dart';
import 'services/push_notification_service.dart';
import 'state/admin_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final prefs = await SharedPreferences.getInstance();
  runApp(AdminApp(prefs: prefs));
}

class AdminApp extends StatelessWidget {
  final SharedPreferences? prefs;
  const AdminApp({super.key, this.prefs});

  static ThemeData _theme(Brightness brightness, Color brandColor) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brandColor,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: brightness == Brightness.dark
          ? const Color(0xFF111318)
          : const Color(0xFFF8F9FC),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: brightness == Brightness.dark
            ? const Color(0xFF161922)
            : Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: brightness == Brightness.dark
            ? const Color(0xFF1D212C)
            : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark
            ? const Color(0xFF181C26)
            : const Color(0xFFF4F6FA),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.35),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider(create: (_) => AdminAuthService()),
        Provider(create: (_) => ConfigService()),
        Provider(create: (_) => CatalogService()),
        Provider(
          create: (ctx) => CategoryService(
            catalogService: ctx.read<CatalogService>(),
          ),
        ),
        Provider(
          create: (ctx) => HomeLayoutService(
            catalogService: ctx.read<CatalogService>(),
          ),
        ),
        Provider(create: (_) => PushNotificationService()),
        ChangeNotifierProvider(create: (_) => AdminState(prefs: prefs)),
      ],
      child: Consumer<AdminState>(
        builder: (context, state, _) {
          return MaterialApp(
            title: 'Pixel Art Admin',
            debugShowCheckedModeBanner: false,
            theme: _theme(Brightness.light, state.flavor.brandColor),
            darkTheme: _theme(Brightness.dark, state.flavor.brandColor),
            themeMode: state.themeMode,
            home: const _AuthGate(),
          );
        },
      ),
    );
  }
}

/// Routes to login or the admin shell based on Firebase Auth state.
class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AdminAuthService>();
    return StreamBuilder<User?>(
      stream: auth.authState,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data == null) return const LoginScreen();
        return const ShellScreen();
      },
    );
  }
}
