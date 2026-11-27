import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() => runApp(const BangleApp());

class BangleApp extends StatelessWidget {
  const BangleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bangle Stock',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.pink,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
