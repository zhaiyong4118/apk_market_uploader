import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'theme.dart';
import 'widgets.dart';

/// 打开包名配置编辑弹窗。[existingPackageName] 非空表示编辑已有配置。
Future<void> showProfileEditor(
  BuildContext context,
  WidgetRef ref, {
  String? existingPackageName,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ProfileEditor(existingPackageName: existingPackageName),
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

  MarketCredential _credentialOf(MarketType m) {
    final fields = <String, String>{
      for (final e in _fieldCtrls[m]!.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    return MarketCredential(
      type: m,
      enabled: _enabled[m] ?? false,
      fields: fields,
    );
  }

  Future<void> _save() async {
    // 先收集"启用但缺必填"的市场,便于给出精确提示。
    MarketType? firstIncomplete;
    List<String> missingLabels = const [];
    for (final m in kAllMarkets) {
      final cred = _credentialOf(m);
      if (cred.isIncomplete) {
        firstIncomplete = m;
        missingLabels = cred.missingRequiredLabels;
        break;
      }
    }

    final formOk = _formKey.currentState?.validate() ?? false;
    if (!formOk || firstIncomplete != null) {
      if (firstIncomplete != null) {
        _snack(
          '「${firstIncomplete.displayName}」缺少必填凭证：${missingLabels.join('、')}',
          error: true,
        );
      }
      return;
    }

    final packageName = _pkg.text.trim();
    final markets = <MarketType, MarketCredential>{
      for (final m in kAllMarkets) m: _credentialOf(m),
    };
    final profile = AppProfile(
      packageName: packageName,
      displayName: _displayName.text.trim(),
      markets: markets,
    );
    final controller = ref.read(appControllerProvider.notifier);
    final old = widget.existingPackageName;
    try {
      if (old != null && old != packageName) {
        // 包名变更:清理旧配置(含其本机凭证)。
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
      _snack('保存失败: $e', error: true);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
        backgroundColor: error ? AppColors.danger : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existingPackageName == null;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isNew ? '新增应用配置' : '编辑应用配置',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            '填写各市场 API 凭证，启用后可用于状态查询与发布 APK',
                            style: TextStyle(
                                fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close, size: 19),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _pkg,
                            decoration: const InputDecoration(
                              labelText: '包名 (applicationId)',
                              hintText: 'com.example.app',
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
                                      p.packageName !=
                                          widget.existingPackageName);
                              if (dup) return '该包名已存在';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _displayName,
                            decoration: const InputDecoration(
                              labelText: '应用名（可选）',
                              hintText: '便于识别',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      '市场凭证',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '开启需要发布的市场并填写凭证；未填必填项将无法保存。',
                      style:
                          TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    for (final m in kAllMarkets) _marketCard(m),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 20, 14),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline,
                        size: 13, color: AppColors.textTertiary),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Secret / 密钥等敏感字段单独保存在本机沙盒文件，不写入普通配置。',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: AppColors.textTertiary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _save,
                      child: const Text('保存配置'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _marketCard(MarketType m) {
    final info = m.info;
    final enabled = _enabled[m] ?? false;
    final brand = marketColor(m);
    final caps = <String>[
      if (info.supportsStatusQuery) '支持状态查询',
      if (info.supportsUploadOnly) '支持仅上传',
    ];
    final capText = caps.isEmpty ? '上传即提交审核' : caps.join(' · ');
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: enabled ? brand.withValues(alpha: 0.035) : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: enabled ? brand.withValues(alpha: 0.45) : AppColors.border,
          width: enabled ? 1.2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MarketBadge(m, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      info.displayName,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      capText,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.86,
                child: Switch(
                  value: enabled,
                  onChanged: (v) => setState(() => _enabled[m] = v),
                ),
              ),
            ],
          ),
          if (enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 4, 0),
              child: Column(
                children: [
                  for (final f in info.fields) _fieldInput(m, info, f),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _fieldInput(MarketType m, MarketInfo info, CredentialFieldSpec f) {
    final ctrl = _fieldCtrls[m]![f.key]!;
    final obscureKey = '${m.storageKey}.${f.key}';
    final isSecret = f.secret;
    final hiding = _obscure[obscureKey] ?? isSecret;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: ctrl,
        obscureText: isSecret && hiding,
        maxLines: isSecret && hiding ? 1 : (f.multiline ? 3 : 1),
        validator: (v) {
          if (!(_enabled[m] ?? false) || !f.required) return null;
          if ((v?.trim() ?? '').isEmpty) return '请填写 ${f.label}';
          return null;
        },
        decoration: InputDecoration(
          labelText: f.label + (f.required ? ' *' : ''),
          hintText: f.hint,
          suffixIcon: isSecret
              ? IconButton(
                  tooltip: hiding ? '显示' : '隐藏',
                  icon: Icon(
                    hiding ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 17,
                  ),
                  onPressed: () =>
                      setState(() => _obscure[obscureKey] = !hiding),
                )
              : null,
        ),
      ),
    );
  }
}
