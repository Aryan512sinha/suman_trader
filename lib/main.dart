import 'package:flutter/foundation.dart'
    show FlutterError, kDebugMode, kProfileMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'design/st_theme.dart';
import 'design/st_tokens.dart';
import 'screens/auth/login_screen.dart';

void main() {
  final startup = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  if (kProfileMode) {
    final binding = WidgetsBinding.instance;
    binding.addTimingsCallback((frames) {
      final hz = binding.platformDispatcher.views.first.display.refreshRate;
      if (hz <= 0 || frames.isEmpty) return;
      final budgetUs = 1000000 / hz;
      final slow = frames
          .where((frame) =>
              frame.buildDuration.inMicroseconds > budgetUs ||
              frame.rasterDuration.inMicroseconds > budgetUs)
          .length;
      debugPrint(
          '[perf] frames: $slow of ${frames.length} over ${(budgetUs / 1000).toStringAsFixed(1)} ms');
    });
  }
  FlutterError.onError = (details) {
    if (kDebugMode) debugPrint('${details.exception}\n${details.stack}');
  };
  ErrorWidget.builder = (details) {
    if (kDebugMode) {
      debugPrint('${details.exception}\n${details.stack}');
    }
    return MaterialApp(
      home: Scaffold(
        backgroundColor: STTokens.bg,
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
  runApp(BangleApp(cloudReady: _initializeCloud()));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    debugPrint('[perf] login first frame: ${startup.elapsedMilliseconds} ms');
  });
  _removeLegacyCredentials();
}

Future<bool> _initializeCloud() async {
  const envUrl = String.fromEnvironment('SUPABASE_URL');
  const envKey = String.fromEnvironment('SUPABASE_KEY');
  final url = envUrl.isNotEmpty ? envUrl : supabaseUrl;
  final key = envKey.isNotEmpty ? envKey : supabaseAnonKey;
  if (url.isEmpty || key.isEmpty) return false;
  try {
    await Supabase.initialize(url: url, publishableKey: key);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _removeLegacyCredentials() async {
  const storage = FlutterSecureStorage();
  const marker = 'legacy_staff_credentials_removed';
  try {
    if (await storage.read(key: marker) == '1') return;
    await storage.delete(key: 'staff_username');
    await storage.delete(key: 'staff_password');
    await storage.write(key: marker, value: '1');
  } catch (_) {
    debugPrint('Legacy credential cleanup will retry on next launch.');
  }
}

class BangleApp extends StatelessWidget {
  const BangleApp({super.key, this.cloudReady});

  final Future<bool>? cloudReady;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Suman Traders \u00b7 Bangles',
      debugShowCheckedModeBanner: false,
      theme: STTheme.light,
      themeMode: ThemeMode.light,
      home: LoginScreen(cloudReady: cloudReady),
    );
  }
}
