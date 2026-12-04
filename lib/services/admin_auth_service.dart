import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../db/db_helper.dart';

/// Thrown for any recoverable admin-auth validation/state error.
/// [message] is safe to show to the user.
class AdminAuthException implements Exception {
  const AdminAuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Result of a login attempt.
enum LoginOutcome {
  /// Credentials matched; session may start.
  success,

  /// Username/password did not match (attempt counted).
  invalidCredentials,

  /// Too many wrong attempts; locked for [AdminAuthService.lockDuration].
  locked,
}

/// Local, offline admin authentication.
///
/// Storage: a single row in the `admin_account` table of the existing sqflite
/// DB (see [DbHelper]). Only salted SHA-256 hashes are persisted — never the
/// plain password or the plain recovery code.
///
/// Lockout state (failed attempts / lock deadline) is kept in memory per
/// instance, which is enough for a single-device local admin.
class AdminAuthService {
  AdminAuthService({DbHelper? dbHelper}) : _db = dbHelper ?? DbHelper.instance;

  final DbHelper _db;

  static const int maxAttempts = 5;
  static const Duration lockDuration = Duration(seconds: 30);

  static const String _recoveryAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  int _failedAttempts = 0;
  DateTime? _lockedUntil;

  // ---- Validation (pure, static) -----------------------------------------

  /// Returns an error message, or null when [value] is a valid username.
  static String? validateUsername(String value) {
    final trimmed = value.trim();
    if (trimmed.length < 4) return 'Username must be at least 4 characters';
    if (trimmed.contains(' ')) return 'Username cannot contain spaces';
    return null;
  }

  /// Returns an error message, or null when [value] is a valid password.
  static String? validatePassword(String value) {
    if (value.length < 6) return 'Password must be at least 6 characters';
    return null;
  }

  /// Returns an error message, or null when the two passwords match.
  static String? validateConfirmation(String password, String confirm) =>
      password == confirm ? null : 'Passwords do not match';

  // ---- Hashing (pure, static) --------------------------------------------

  /// Cryptographically strong random salt, base64-encoded.
  static String makeSalt([int byteLength = 16]) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64Encode(bytes);
  }

  /// Salted SHA-256 hex digest of [secret]. The same [salt] must be reused to
  /// verify a later attempt.
  static String hashSecret(String secret, String salt) =>
      sha256.convert(utf8.encode('$salt::$secret')).toString();

  /// A fresh one-time 8-character recovery code (no ambiguous 0/O/1/I/L).
  static String generateRecoveryCode() {
    final random = Random.secure();
    return List<String>.generate(
      8,
      (_) => _recoveryAlphabet[random.nextInt(_recoveryAlphabet.length)],
    ).join();
  }

  // ---- Lockout state ------------------------------------------------------

  bool get isLocked =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  /// Seconds left in the current lock, or 0 when not locked.
  int get lockSecondsRemaining {
    if (!isLocked) return 0;
    return _lockedUntil!.difference(DateTime.now()).inSeconds + 1;
  }

  int get remainingAttempts =>
      (_failedAttempts >= maxAttempts ? 0 : maxAttempts - _failedAttempts)
          .clamp(0, maxAttempts);

  // ---- Account lifecycle --------------------------------------------------

  Future<bool> adminExists() async {
    final rows =
        await (await _db.db).query('admin_account', columns: ['id'], limit: 1);
    return rows.isNotEmpty;
  }

  /// Creates the admin account and returns the plain recovery code so it can be
  /// shown once. Only its hash is stored.
  Future<String> createAdmin({
    required String username,
    required String password,
  }) async {
    final usernameError = validateUsername(username);
    if (usernameError != null) throw AdminAuthException(usernameError);
    final passwordError = validatePassword(password);
    if (passwordError != null) throw AdminAuthException(passwordError);
    if (await adminExists()) {
      throw const AdminAuthException('An admin account already exists');
    }

    final salt = makeSalt();
    final recoveryCode = generateRecoveryCode();
    final recoverySalt = makeSalt();
    await (await _db.db).insert('admin_account', {
      'id': 1,
      'username': username.trim(),
      'passwordHash': hashSecret(password, salt),
      'salt': salt,
      'recoveryHash': hashSecret(recoveryCode, recoverySalt),
      'recoverySalt': recoverySalt,
    });
    _failedAttempts = 0;
    _lockedUntil = null;
    return recoveryCode;
  }

  /// Verifies credentials, applying the 30-second lockout after 5 failures.
  Future<LoginOutcome> login({
    required String username,
    required String password,
  }) async {
    if (isLocked) return LoginOutcome.locked;

    final rows = await (await _db.db).query('admin_account', limit: 1);
    if (rows.isEmpty) return LoginOutcome.invalidCredentials;
    final row = rows.first;

    final matches = row['username'] == username.trim() &&
        hashSecret(password, row['salt'] as String) == row['passwordHash'];
    if (matches) {
      _failedAttempts = 0;
      _lockedUntil = null;
      return LoginOutcome.success;
    }

    _failedAttempts++;
    if (_failedAttempts >= maxAttempts) {
      _lockedUntil = DateTime.now().add(lockDuration);
      return LoginOutcome.locked;
    }
    return LoginOutcome.invalidCredentials;
  }

  /// Resets the password after verifying username + recovery code. Returns a
  /// freshly generated recovery code (only its hash is stored).
  Future<String> resetPassword({
    required String username,
    required String recoveryCode,
    required String newPassword,
  }) async {
    final passwordError = validatePassword(newPassword);
    if (passwordError != null) throw AdminAuthException(passwordError);

    final rows = await (await _db.db).query('admin_account', limit: 1);
    if (rows.isEmpty) {
      throw const AdminAuthException('No admin account found');
    }
    final row = rows.first;
    final recoveryMatches =
        row['username'] == username.trim() &&
            hashSecret(recoveryCode.trim().toUpperCase(),
                    row['recoverySalt'] as String) ==
                row['recoveryHash'];
    if (!recoveryMatches) {
      throw const AdminAuthException('Invalid username or recovery code');
    }

    final newRecoveryCode = generateRecoveryCode();
    final salt = makeSalt();
    final recoverySalt = makeSalt();
    await (await _db.db).update(
      'admin_account',
      {
        'passwordHash': hashSecret(newPassword, salt),
        'salt': salt,
        'recoveryHash': hashSecret(newRecoveryCode, recoverySalt),
        'recoverySalt': recoverySalt,
      },
      where: 'id = 1',
    );
    _failedAttempts = 0;
    _lockedUntil = null;
    return newRecoveryCode;
  }

  /// Changes the username after verifying the current password.
  Future<void> changeUsername({
    required String currentPassword,
    required String newUsername,
  }) async {
    final usernameError = validateUsername(newUsername);
    if (usernameError != null) throw AdminAuthException(usernameError);

    final row = await _requireAdminRow();
    _verifyPassword(row, currentPassword);
    await (await _db.db).update(
      'admin_account',
      {'username': newUsername.trim()},
      where: 'id = 1',
    );
  }

  /// Changes the password after verifying the current password.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final passwordError = validatePassword(newPassword);
    if (passwordError != null) throw AdminAuthException(passwordError);
    final confirmError = validateConfirmation(newPassword, confirmPassword);
    if (confirmError != null) throw AdminAuthException(confirmError);

    final row = await _requireAdminRow();
    _verifyPassword(row, currentPassword);

    final salt = makeSalt();
    await (await _db.db).update(
      'admin_account',
      {'passwordHash': hashSecret(newPassword, salt), 'salt': salt},
      where: 'id = 1',
    );
  }

  // ---- Internals ----------------------------------------------------------

  Future<Map<String, Object?>> _requireAdminRow() async {
    final rows = await (await _db.db).query('admin_account', limit: 1);
    if (rows.isEmpty) {
      throw const AdminAuthException('No admin account found');
    }
    return rows.first;
  }

  void _verifyPassword(Map<String, Object?> row, String password) {
    if (hashSecret(password, row['salt'] as String) != row['passwordHash']) {
      throw const AdminAuthException('Current password is incorrect');
    }
  }
}
