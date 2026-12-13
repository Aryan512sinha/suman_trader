import '../../design/st_tokens.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'login_screen.dart';
import '../../design/st_theme.dart';
import '../../widgets/st_logo.dart';

/// Splash screen: brand gradient, ST emblem, serif title, auto-navigates to Login after ~2s.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _navigateLater();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _navigateLater() {
    _timer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: STTheme.light,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.9,
                colors: [STTokens.primary, STTokens.primaryDark],
              ),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const StLogo(size: 130, color: STTokens.accentOnDark),
                  const SizedBox(height: 24),
                  Text(
                    'SUMAN TRADERS',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: STTokens.accentOnDark,
                          letterSpacing: 1.6,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'BANGLES \u00b7 WHOLESALE & RETAIL',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: STTokens.accentOnDark.withValues(alpha: 0.85),
                          letterSpacing: 1.0,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
