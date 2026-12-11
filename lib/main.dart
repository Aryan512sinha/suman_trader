import 'package:flutter/material.dart' as material;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'screens/auth/splash_screen.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  await storage.delete(key: 'staff_username');
  await storage.delete(key: 'staff_password');
  const envUrl = String.fromEnvironment('SUPABASE_URL');
  const envKey = String.fromEnvironment('SUPABASE_KEY');
  final url = envUrl.isNotEmpty ? envUrl : supabaseUrl;
  final key = envKey.isNotEmpty ? envKey : supabaseAnonKey;
  if (url.isNotEmpty && key.isNotEmpty) {
    await Supabase.initialize(url: url, anonKey: key);
  }
  material.FlutterError.onError = (details) {
    material.debugPrint(details.exceptionAsString());
  };
  material.ErrorWidget.builder = (details) {
    material.debugPrint('${details.exception}\n${details.stack}');
    return material.MaterialApp(
      home: material.Scaffold(
        backgroundColor: const Color(0xFFF5F2E8),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Something went wrong'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {},
                      child: const Text('Back to login'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  };
  runApp(const BangleApp());
}

class BangleApp extends StatelessWidget {
  const BangleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Suman Traders \u00b7 Bangles',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: const SplashScreen(),
    );
  }
}
