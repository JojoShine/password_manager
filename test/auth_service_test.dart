import 'package:flutter_test/flutter_test.dart';
import 'package:password_manager/services/auth_service.dart';
import 'package:password_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final authService = AuthService.instance;

  Future<void> initializeWithEmptyStorage() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
    await authService.initialize();
  }

  test('a new process starts with a locked session', () async {
    await initializeWithEmptyStorage();

    expect(authService.isSessionUnlocked, isFalse);
    expect(await authService.needsAuthentication(), isTrue);
  });

  test('setting the master password unlocks the current session', () async {
    await initializeWithEmptyStorage();

    await authService.setMasterPassword(
        'test master phrase', 'test master phrase');

    expect(authService.isSessionUnlocked, isTrue);
    expect(authService.getCurrentMasterPassword(), 'test master phrase');
    expect(await authService.needsAuthentication(), isFalse);
  });

  test('new master passwords require six characters excluding outer spaces',
      () async {
    await initializeWithEmptyStorage();
    for (final password in ['', '12345', ' 12345 ', '      ']) {
      expect(
          AuthService.validatePasswordStrength(password)['isValid'], isFalse);
      await expectLater(authService.setMasterPassword(password, password),
          throwsArgumentError);
      expect(authService.isSessionUnlocked, isFalse);
    }
    const phrase = '今天风和日丽';
    expect(await authService.setMasterPassword(phrase, phrase), isTrue);
  });

  test('six digits are accepted even when strength is low', () async {
    for (final password in ['012345', '111111']) {
      await initializeWithEmptyStorage();
      final strength = AuthService.validatePasswordStrength(password);
      expect(strength['isValid'], isTrue);
      expect(strength['score'], lessThan(2));
      await authService.setMasterPassword(password, password);
      await authService.lockApp();
      expect(await authService.verifyMasterPassword(password), isTrue);
    }
  });

  test('invalid changes preserve the original master password', () async {
    await initializeWithEmptyStorage();
    const old = 'test master phrase';
    const next = 'replacement master phrase';
    await authService.setMasterPassword(old, old);
    await expectLater(authService.changeMasterPassword(old, '12345', '12345'),
        throwsArgumentError);
    await expectLater(
        authService.changeMasterPassword(old, next, old), throwsArgumentError);
    await expectLater(
        authService.changeMasterPassword(old, old, old), throwsArgumentError);
    await expectLater(authService.changeMasterPassword('wrong', next, next),
        throwsArgumentError);
    await authService.lockApp();
    expect(await authService.verifyMasterPassword(old), isTrue);
  });

  test('too many wrong current passwords lock the active session', () async {
    await initializeWithEmptyStorage();
    await authService.setMasterPassword(
        'test master phrase', 'test master phrase');
    const next = 'replacement master phrase';
    for (var i = 0; i < 5; i++) {
      await expectLater(authService.changeMasterPassword('wrong', next, next),
          throwsA(i < 4 ? isA<ArgumentError>() : isA<Exception>()));
    }
    expect(authService.isSessionUnlocked, isFalse);
    expect(authService.isLockedOut(), isTrue);
    expect(authService.hasCurrentMasterPassword(), isFalse);
  });

  test('locking is idempotent and does not rewrite the unlock timestamp',
      () async {
    await initializeWithEmptyStorage();
    await authService.setMasterPassword(
        'test master phrase', 'test master phrase');
    final unlockTime = (await authService.getCurrentSettings()).lastUnlockTime;

    await authService.lockApp();
    await authService.lockApp();

    expect(authService.isSessionUnlocked, isFalse);
    expect(await authService.needsAuthentication(), isTrue);
    expect(await authService.needsAuthentication(), isTrue);
    expect(
      (await authService.getCurrentSettings()).lastUnlockTime,
      unlockTime,
    );
  });

  test('automatic lock timeout has one settings source', () async {
    await initializeWithEmptyStorage();

    await authService.updateAutoLockTimeout(45);

    expect(SettingsService.instance.lockTimeoutMinutes, 45);
    expect(await authService.getAutoLockTimeout(), 45);
  });
}
