import 'package:flutter/material.dart';

import '../models/password_entry.dart';
import '../services/auth_service.dart';
import '../services/sensitive_clipboard.dart';
import '../theme/internal_ui_theme.dart';

Future<void> copyCredential(
    BuildContext context, String value, String label) async {
  if (!AuthService.instance.isSessionUnlocked) return;
  String message;
  try {
    await SensitiveClipboard.copy(value);
    if (!AuthService.instance.isSessionUnlocked) {
      await SensitiveClipboard.clear();
      return;
    }
    message = '$label已复制，${SensitiveClipboard.lifetime.inSeconds} 秒后自动清除';
  } catch (_) {
    message = '复制失败，请检查剪贴板权限';
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
}

Future<void> chooseCredentialCopy(
    BuildContext context, PasswordEntry entry) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      shape: InternalUiTheme.dialogShape(context),
      title: const Text('选择复制内容'),
      content: const Text('完整记录会将明文密码、账号、备注和自定义字段一起放入剪贴板。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        TextButton(
            onPressed: () => Navigator.pop(context, 'all'),
            child: const Text('确认复制完整记录')),
        TextButton(
            onPressed: () => Navigator.pop(context, 'account'),
            child: const Text('仅复制账号')),
        ElevatedButton(
            onPressed: () => Navigator.pop(context, 'password'),
            child: const Text('仅复制密码')),
      ],
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'account') return copyCredential(context, entry.username, '账号');
  if (choice == 'password') {
    return copyCredential(context, entry.password, '密码');
  }
  if (choice != 'all') return;

  final lines = [
    entry.title,
    if (entry.website?.isNotEmpty == true) '网站/应用：${entry.website}',
    '账号：${entry.username}',
    '密码：${entry.password}',
    for (final field in entry.customFields.entries)
      '${field.key}：${field.value}',
    if (entry.notes?.isNotEmpty == true) '备注：${entry.notes}',
  ];
  await copyCredential(context, lines.join('\n'), '完整记录');
}
