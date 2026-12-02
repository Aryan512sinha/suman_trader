import 'package:flutter/foundation.dart';

enum AppRole { admin, staff }

/// Minimal session holder: who is logged in.
class AuthSession extends ChangeNotifier {
  AuthSession._();
  static final AuthSession instance = AuthSession._();

  AppRole? _role;

  AppRole? get role => _role;

  bool get isLoggedIn => _role != null;

  void login(AppRole role) {
    _role = role;
    notifyListeners();
  }

  void logout() {
    _role = null;
    notifyListeners();
  }
}
