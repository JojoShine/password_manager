import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:password_manager/main.dart';
import 'package:password_manager/models/password_entry.dart';
import 'package:password_manager/services/import_export_service.dart';
import 'package:password_manager/widgets/credential_copy.dart';
import 'package:password_manager/pages/login_page.dart';
import 'package:password_manager/pages/settings_page.dart';
import 'package:password_manager/services/auth_service.dart';
import 'package:password_manager/services/settings_service.dart';
import 'package:password_manager/widgets/export_options_dialog.dart';
import 'package:password_manager/widgets/password_generator_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const initial = 'test master phrase';
  final auth = AuthService.instance;
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
    await auth.initialize();
    await auth.setMasterPassword(initial, initial);
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
  }

  String? clipboard;
  void mockClipboard() {
    clipboard = null;
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'] as String;
      }
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }

  testWidgets('JSON export starts encrypted, plaintext stays opt-in',
      (tester) async {
    await show(tester, const ExportOptionsDialog());
    expect(find.text('安全提示'), findsOneWidget);
    await tester.tap(find.text('明文导出'));
    await tester.pumpAndSettle();
    expect(find.text('安全警告'), findsOneWidget);
  });

  testWidgets('system lock dismisses sensitive dialogs and locks the session',
      (tester) async {
    await show(tester, const AuthWrapper());
    showDialog<void>(
        context: tester.element(find.byType(Scaffold).first),
        builder: (_) => const AlertDialog(title: Text('secret')));
    await tester.pumpAndSettle();
    await binding.defaultBinaryMessenger.handlePlatformMessage(
        'me.tbtparent.lockora/security',
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('screenLocked')),
        (_) {});
    await tester.pumpAndSettle();
    expect(auth.isSessionUnlocked, isFalse);
    expect(auth.hasCurrentMasterPassword(), isFalse);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('secret'), findsNothing);
  });

  testWidgets(
      'settings changes the master password after verifying the old one',
      (tester) async {
    await show(tester, const SettingsPage());
    await tester.ensureVisible(find.text('修改主密码'));
    await tester.tap(find.text('修改主密码'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    expect(fields, findsNWidgets(3));
    const next = '654321';
    await tester.enterText(fields.at(0), initial);
    await tester.enterText(fields.at(1), next);
    await tester.enterText(fields.at(2), next);
    await tester.tap(find.text('确认修改'));
    await tester.pumpAndSettle();
    expect(auth.getCurrentMasterPassword(), next);
    await auth.lockApp();
    expect(await auth.verifyMasterPassword(initial), isFalse);
    expect(await auth.verifyMasterPassword(next), isTrue);
  });

  final entry = PasswordEntry(
      title: 'Test',
      username: 'account',
      password: 'fixture-secret',
      notes: 'private note');

  test('default JSON backup restores only with its original password',
      () async {
    final directory = await Directory.systemTemp.createTemp('lockora-export-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/backup.json');
    FilePicker.platform = _ExportPicker(file.path);
    final service = ImportExportService.instance;
    expect(await service.exportPasswords([entry], masterPassword: initial),
        file.path);
    final contents = await file.readAsString();
    expect(jsonDecode(contents)['encrypted'], isTrue);
    expect(contents, isNot(contains(entry.password)));
    expect(
        (await service.importPasswordsFromContent(contents, 'wrong')).success,
        isFalse);
    final restored =
        await service.importPasswordsFromContent(contents, initial);
    expect(restored.success, isTrue, reason: restored.errorMessage);
    expect(restored.passwords.single.password, entry.password);
    expect((await service.importPasswords()).needsDecryption, isTrue);
    expect((await service.importPasswords(initial)).passwords.single.password,
        entry.password);
  });

  testWidgets(
      'sharing requires consent and single-field copies exclude the other fields',
      (tester) async {
    mockClipboard();
    await show(
        tester,
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => chooseCredentialCopy(context, entry),
                    child: const Text('分享')))));
    Future<void> choose(String action) async {
      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await choose('取消');
    expect(clipboard, isNull);
    await choose('仅复制账号');
    expect(clipboard, entry.username);
    await choose('仅复制密码');
    expect(clipboard, entry.password);
    await choose('确认复制完整记录');
    expect(clipboard, contains(entry.notes!));
    expect(clipboard, contains(entry.password));
    await auth.lockApp();
    expect(clipboard, isEmpty);
  });

  testWidgets(
      'generated password expires after 30s without overwriting newer content',
      (tester) async {
    mockClipboard();
    await show(tester, const Scaffold(body: PasswordGeneratorDialog()));
    final copy = find.byIcon(Icons.copy);
    await tester.tap(copy.first);
    await tester.pump(const Duration(seconds: 29));
    expect(clipboard, isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(clipboard, isEmpty);
    await tester.tap(copy.first);
    await tester.pump();
    clipboard = 'unrelated';
    await tester.pump(const Duration(seconds: 30));
    expect(clipboard, 'unrelated');
  });
}

class _ExportPicker extends FilePicker {
  _ExportPicker(this.path);
  final String path;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
            path: path, name: 'backup.json', size: await File(path).length())
      ]);

  @override
  Future<String?> saveFile(
          {String? dialogTitle,
          String? fileName,
          String? initialDirectory,
          FileType type = FileType.any,
          List<String>? allowedExtensions,
          List<int>? bytes,
          bool lockParentWindow = false}) async =>
      path;
}
