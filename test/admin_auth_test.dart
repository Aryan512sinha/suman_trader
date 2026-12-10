import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/services/admin_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'admin_auth_test.db';
    final path = await getDatabasesPath();
    await databaseFactory.deleteDatabase('$path/${DbHelper.dbName}');
  });

  setUp(() async {
    final db = await DbHelper.instance.db;
    await db.delete('admin_account');
  });

  AdminAuthService fresh() => AdminAuthService();

  group('hashing', () {
    test('salted SHA-256 is deterministic per salt and hides the secret', () {
      const secret = 'hunter2';
      final salt = AdminAuthService.makeSalt();
      final a = AdminAuthService.hashSecret(secret, salt);
      final b = AdminAuthService.hashSecret(secret, salt);

      expect(a, b, reason: 'same salt+secret must hash identically');
      expect(a, isNot(secret));
      expect(a.length, 64, reason: 'SHA-256 hex digest length');
    });

    test('different salts produce different hashes for the same secret', () {
      const secret = 'hunter2';
      final h1 = AdminAuthService.hashSecret(secret, AdminAuthService.makeSalt());
      final h2 = AdminAuthService.hashSecret(secret, AdminAuthService.makeSalt());
      expect(h1, isNot(h2));
    });

    test('recovery codes are 8 chars from the unambiguous alphabet', () {
      final code = AdminAuthService.generateRecoveryCode();
      expect(code.length, 8);
      expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')));
    });
  });

  group('validation', () {
    test('username rules', () {
      expect(AdminAuthService.validateUsername('abc'), isNotNull);
      expect(AdminAuthService.validateUsername('ab cd'), isNotNull);
      expect(AdminAuthService.validateUsername('abcd'), isNull);
      expect(AdminAuthService.validateUsername('  admin  '), isNull);
    });

    test('password rules', () {
      expect(AdminAuthService.validatePassword('12345'), isNotNull);
      expect(AdminAuthService.validatePassword('123456'), isNull);
    });

    test('confirmation must match', () {
      expect(AdminAuthService.validateConfirmation('a', 'b'), isNotNull);
      expect(AdminAuthService.validateConfirmation('a', 'a'), isNull);
    });
  });

  group('createAdmin', () {
    test('stores only hashes and returns a one-time recovery code', () async {
      final auth = fresh();
      final code = await auth.createAdmin(
        username: 'admin',
        password: 'secret1',
      );

      expect(code.length, 8);
      expect(await auth.adminExists(), isTrue);

      final row = (await (await DbHelper.instance.db).query('admin_account')).first;
      expect(row['username'], 'admin');
      expect(row['passwordHash'], isNot('secret1'));
      expect(row['recoveryHash'], isNot(code));
      expect(row['salt'], isNotNull);
    });

    test('rejects a second account', () async {
      final auth = fresh();
      await auth.createAdmin(username: 'admin', password: 'secret1');
      expect(
        () => fresh().createAdmin(username: 'admin2', password: 'secret2'),
        throwsA(isA<AdminAuthException>()),
      );
    });

    test('rejects invalid input', () {
      final auth = fresh();
      expect(
        () => auth.createAdmin(username: 'ab', password: 'secret1'),
        throwsA(isA<AdminAuthException>()),
      );
      expect(
        () => auth.createAdmin(username: 'admin', password: '123'),
        throwsA(isA<AdminAuthException>()),
      );
    });
  });

  group('login', () {
    setUp(() async {
      await fresh().createAdmin(username: 'admin', password: 'secret1');
    });

    test('succeeds with correct credentials', () async {
      final outcome = await fresh().login(username: 'admin', password: 'secret1');
      expect(outcome, LoginOutcome.success);
    });

    test('fails with wrong password and counts down attempts', () async {
      final auth = fresh();
      final outcome = await auth.login(username: 'admin', password: 'wrong');
      expect(outcome, LoginOutcome.invalidCredentials);
      expect(auth.remainingAttempts, AdminAuthService.maxAttempts - 1);
    });

    test('locks for 30s after 5 wrong attempts', () async {
      final auth = fresh();
      for (var i = 0; i < AdminAuthService.maxAttempts; i++) {
        await auth.login(username: 'admin', password: 'wrong');
      }
      expect(auth.isLocked, isTrue);
      expect(auth.lockSecondsRemaining, greaterThan(0));
      expect(auth.lockSecondsRemaining, lessThanOrEqualTo(
          AdminAuthService.lockDuration.inSeconds + 1));

      // Even the correct password is blocked while locked.
      final blocked = await auth.login(username: 'admin', password: 'secret1');
      expect(blocked, LoginOutcome.locked);
    });

    test('a successful login resets the failure counter', () async {
      final auth = fresh();
      await auth.login(username: 'admin', password: 'wrong');
      await auth.login(username: 'admin', password: 'wrong');
      expect(auth.remainingAttempts, AdminAuthService.maxAttempts - 2);

      await auth.login(username: 'admin', password: 'secret1');
      expect(auth.remainingAttempts, AdminAuthService.maxAttempts);
      expect(auth.isLocked, isFalse);
    });
  });

  group('resetPassword', () {
    late String recoveryCode;
    setUp(() async {
      recoveryCode =
          await fresh().createAdmin(username: 'admin', password: 'secret1');
    });

    test('rejects a wrong recovery code', () {
      expect(
        () => fresh().resetPassword(
          username: 'admin',
          recoveryCode: 'WRONG123',
          newPassword: 'newpass1',
        ),
        throwsA(isA<AdminAuthException>()),
      );
    });

    test('resets the password and issues a new recovery code', () async {
      final auth = fresh();
      final newCode = await auth.resetPassword(
        username: 'admin',
        recoveryCode: recoveryCode.toLowerCase(),
        newPassword: 'newpass1',
      );
      expect(newCode.length, 8);
      expect(newCode, isNot(recoveryCode));

      // Old password no longer works; new one does.
      expect(await fresh().login(username: 'admin', password: 'secret1'),
          LoginOutcome.invalidCredentials);
      expect(await fresh().login(username: 'admin', password: 'newpass1'),
          LoginOutcome.success);

      // The freshly issued code can be reused for another reset.
      final again = await fresh().resetPassword(
        username: 'admin',
        recoveryCode: newCode,
        newPassword: 'another1',
      );
      expect(again.length, 8);
    });
  });

  group('change credentials', () {
    setUp(() async {
      await fresh().createAdmin(username: 'admin', password: 'secret1');
    });

    test('change username requires the current password', () async {
      final auth = fresh();
      await auth.changeUsername(
        currentPassword: 'secret1',
        newUsername: 'boss',
      );
      expect(await auth.login(username: 'boss', password: 'secret1'),
          LoginOutcome.success);

      expect(
        () => fresh().changeUsername(
          currentPassword: 'nope',
          newUsername: 'x',
        ),
        throwsA(isA<AdminAuthException>()),
      );
    });

    test('change password requires the correct current password', () async {
      final auth = fresh();
      await auth.changePassword(
        currentPassword: 'secret1',
        newPassword: 'brandnew1',
        confirmPassword: 'brandnew1',
      );
      expect(await fresh().login(username: 'admin', password: 'brandnew1'),
          LoginOutcome.success);

      expect(
        () => fresh().changePassword(
          currentPassword: 'wrong',
          newPassword: 'whatever1',
          confirmPassword: 'whatever1',
        ),
        throwsA(isA<AdminAuthException>()),
      );
    });
  });
}