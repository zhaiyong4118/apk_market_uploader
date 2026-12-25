import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'market_guide_dialog.dart';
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
  final Map<String, bool> _obscure = {};
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _pkg = TextEditingController();
    _displayName = TextEditingController();
    for (final m in kAllMarkets) {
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
    return MarketCredential(type: m, fields: fields);
  }

  /// 该市场是否已填写任意内容(用于校验与状态展示)。
  bool _hasValue(MarketType m) =>
      _fieldCtrls[m]!.values.any((c) => c.text.trim().isNotEmpty);

  Future<void> _save() async {
    // 先收集"填了部分但缺必填"的市场,便于给出精确提示。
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

  Future<void> _delete() async {
    final pkg = widget.existingPackageName;
    if (pkg == null) return;
    final ok = await confirmDeleteProfile(context, pkg);
    if (!ok || !mounted) return;
    try {
      await ref.read(appControllerProvider.notifier).deleteProfile(pkg);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack('删除失败: $e', error: true);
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
                            '填写各市场 API 凭证即可启用对应市场，未填写完整的不允许使用',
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
                      '填写完整的市场即可用于查询与发布；Secret / 密钥等敏感字段单独保存在本机沙盒文件。',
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
                padding: const EdgeInsets.fromLTRB(16, 12, 20, 14),
                child: Row(
                  children: [
                    if (!isNew)
                      TextButton.icon(
                        onPressed: _delete,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('删除配置'),
                      ),
                    const Spacer(),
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
    final brand = marketColor(m);
    final cred = _credentialOf(m);
    final configured = cred.isConfigured;
    final incomplete = cred.isIncomplete;
    final caps = <String>[
      if (info.supportsStatusQuery) '支持状态查询',
      if (info.supportsUploadOnly) '支持仅上传',
    ];
    final capText = caps.isEmpty ? '上传即提交审核' : caps.join(' · ');
    final statusPill = configured
        ? const StatusPill(text: '已配置', color: AppColors.success)
        : incomplete
            ? const StatusPill(text: '待完善', color: AppColors.warning)
            : const StatusPill(text: '未配置', color: AppColors.textTertiary);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: configured ? brand.withValues(alpha: 0.035) : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: configured
              ? brand.withValues(alpha: 0.45)
              : incomplete
                  ? AppColors.warning.withValues(alpha: 0.4)
                  : AppColors.border,
          width: configured ? 1.2 : 1,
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
              const SizedBox(width: 8),
              statusPill,
              IconButton(
                tooltip: '配置指引',
                icon: const Icon(
                  Icons.help_outline,
                  size: 17,
                  color: AppColors.textTertiary,
                ),
                onPressed: () => showMarketGuideDialog(context, m),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
            child: Column(
              children: [
                for (final f in info.fields) _fieldInput(m, f),
              ],
            ),
          ),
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
        maxLines: isSecret && hiding ? 1 : (f.multiline ? 3 : 1),
        onChanged: (_) => setState(() {}),
        validator: (v) {
          if (!f.required) return null;
          if (!_hasValue(m)) return null;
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
                    hiding
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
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
