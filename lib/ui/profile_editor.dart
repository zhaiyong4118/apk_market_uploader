import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';

/// 打开包名配置编辑弹窗。[existingPackageName] 非空表示编辑已有配置。
Future<void> showProfileEditor(
  BuildContext context,
  WidgetRef ref, {
  String? existingPackageName,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: _ProfileEditor(existingPackageName: existingPackageName),
      ),
    ),
  );
}

class _ProfileEditor extends ConsumerStatefulWidget {
  const _ProfileEditor({this.existingPackageName});
  final String? existingPackageName;

  @override
  ConsumerState<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends ConsumerState<_ProfileEditor> {
  late final TextEditingController _pkg;
  late final TextEditingController _displayName;
  // market -> (fieldKey -> controller)
  final Map<MarketType, Map<String, TextEditingController>> _fieldCtrls = {};
  final Map<MarketType, bool> _enabled = {};
  final Map<String, bool> _obscure = {};
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _pkg = TextEditingController();
    _displayName = TextEditingController();
    for (final m in kAllMarkets) {
      _enabled[m] = false;
      _fieldCtrls[m] = {
        for (final f in m.info.fields) f.key: TextEditingController(),
      };
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final pkg = widget.existingPackageName;
    if (pkg == null) return;
    final profile = ref
        .read(appControllerProvider)
        .profiles
        .where((p) => p.packageName == pkg)
        .firstOrNull;
    if (profile == null) return;
    _pkg.text = profile.packageName;
    _displayName.text = profile.displayName;
    for (final m in kAllMarkets) {
      final cred = profile.credential(m);
      _enabled[m] = cred.enabled;
      cred.fields.forEach((k, v) => _fieldCtrls[m]![k]?.text = v);
    }
  }

  @override
  void dispose() {
    _pkg.dispose();
    _displayName.dispose();
    for (final m in _fieldCtrls.keys) {
      _fieldCtrls[m]!.forEach((_, c) => c.dispose());
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final packageName = _pkg.text.trim();
    final markets = <MarketType, MarketCredential>{};
    for (final m in kAllMarkets) {
      final fields = <String, String>{
        for (final e in _fieldCtrls[m]!.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      };
      markets[m] = MarketCredential(
        type: m,
        enabled: _enabled[m] ?? false,
        fields: fields,
      );
    }
    final profile = AppProfile(
      packageName: packageName,
      displayName: _displayName.text.trim(),
      markets: markets,
    );
    final controller = ref.read(appControllerProvider.notifier);
    final old = widget.existingPackageName;
    try {
      if (old != null && old != packageName) {
        // 包名变更:清理旧配置(含其 Keychain 凭证)。
        final oldProfile = ref
            .read(appControllerProvider)
            .profiles
            .where((p) => p.packageName == old)
            .firstOrNull;
        if (oldProfile != null) await controller.deleteProfile(old);
      }
      await controller.saveProfile(profile);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('保存失败: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existingPackageName == null;
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                Text(isNew ? '新增配置' : '编辑配置',
                    style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  controller: _pkg,
                  decoration: const InputDecoration(
                    labelText: '包名 (applicationId)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    final s = v?.trim() ?? '';
                    if (s.isEmpty) return '包名不能为空';
                    if (!RegExp(r'^[A-Za-z][\w.]*$').hasMatch(s)) {
                      return '包名格式不合法';
                    }
                    final dup = ref
                        .read(appControllerProvider)
                        .profiles
                        .any((p) =>
                            p.packageName == s &&
                            p.packageName != widget.existingPackageName);
                    if (dup) return '该包名已存在';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _displayName,
                  decoration: const InputDecoration(
                    labelText: '应用名(可选,便于识别)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),
                for (final m in kAllMarkets) _marketSection(m),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _save, child: const Text('保存')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _marketSection(MarketType m) {
    final info = m.info;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: _enabled[m] ?? false,
        tilePadding: EdgeInsets.zero,
        title: Text(info.displayName),
        subtitle: Text(
          info.supportsUploadOnly
              ? (info.supportsStatusQuery ? '支持状态查询 / 仅上传' : '支持仅上传')
              : '上传即提交审核(不支持仅上传/查询)',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: Switch(
          value: _enabled[m] ?? false,
          onChanged: (v) => setState(() => _enabled[m] = v),
        ),
        children: [
          for (final f in info.fields) _fieldInput(m, f),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _fieldInput(MarketType m, CredentialFieldSpec f) {
    final ctrl = _fieldCtrls[m]![f.key]!;
    final obscureKey = '${m.storageKey}.${f.key}';
    final isSecret = f.secret;
    final hiding = _obscure[obscureKey] ?? isSecret;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: ctrl,
        obscureText: isSecret && hiding,
        maxLines: isSecret && hiding ? 1 : (f.multiline ? 4 : 1),
        decoration: InputDecoration(
          labelText: f.label + (f.required ? ' *' : ''),
          hintText: f.hint,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: isSecret
              ? IconButton(
                  icon: Icon(hiding ? Icons.visibility_off : Icons.visibility,
                      size: 18),
                  onPressed: () =>
                      setState(() => _obscure[obscureKey] = !hiding),
                )
              : null,
        ),
      ),
    );
  }
}
