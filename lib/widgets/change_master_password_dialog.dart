import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../theme/internal_ui_theme.dart';

class ChangeMasterPasswordDialog extends StatefulWidget {
  const ChangeMasterPasswordDialog({super.key});

  @override
  State<ChangeMasterPasswordDialog> createState() =>
      _ChangeMasterPasswordDialogState();
}

class _ChangeMasterPasswordDialogState
    extends State<ChangeMasterPasswordDialog> {
  final _old = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_old.text.isEmpty) {
      setState(() => _error = '请输入当前主密码');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final changed = await AuthService.instance.changeMasterPassword(
        _old.text,
        _next.text,
        _confirm.text,
      );
      if (mounted && changed) Navigator.of(context).pop(true);
    } on ArgumentError catch (error) {
      if (mounted) setState(() => _error = error.message as String);
    } catch (_) {
      if (mounted) setState(() => _error = '修改未完成，请检查密码库状态后重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(TextEditingController controller, String label) => TextField(
        controller: controller,
        enabled: !_saving,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: label),
        textInputAction: controller == _confirm
            ? TextInputAction.done
            : TextInputAction.next,
        onSubmitted: controller == _confirm ? (_) => _save() : null,
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        shape: InternalUiTheme.dialogShape(context),
        title: const Text('修改主密码'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('新主密码至少 6 个字符，可使用纯数字。同步设备需改用新密码，已导出的备份仍使用原密码。'),
              _field(_old, '当前主密码'),
              _field(_next, '新主密码'),
              _field(_confirm, '确认新主密码'),
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '正在修改…' : '确认修改')),
        ],
      );
}
