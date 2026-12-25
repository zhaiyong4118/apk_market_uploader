import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'market_guide_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

/// 单个市场的凭证配置弹窗(仅该市场)。
/// [initial] 为该市场已保存的字段值,避免弹窗打开时读取全局状态。
Future<void> showMarketCredentialDialog(
  BuildContext context,
  WidgetRef ref, {
  required String packageName,
  required MarketType market,
  Map<String, String> initial = const {},
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _MarketCredentialDialog(
      packageName: packageName,
      market: market,
      initial: initial,
    ),
  );
}

class _MarketCredentialDialog extends ConsumerStatefulWidget {
  const _MarketCredentialDialog({
    required this.packageName,
    required this.market,
    required this.initial,
  });

  final String packageName;
  final MarketType market;
  final Map<String, String> initial;

  @override
  ConsumerState<_MarketCredentialDialog> createState() =>
      _MarketCredentialDialogState();
}

class _MarketCredentialDialogState
    extends ConsumerState<_MarketCredentialDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _ctrls;
  final Map<String, bool> _obscure = {};
  bool _saving = false;

  MarketType get _m => widget.market;

  @override
  void initState() {
    super.initState();
    _ctrls = {
      for (final f in _m.info.fields)
        f.key: TextEditingController(text: widget.initial[f.key] ?? ''),
    };
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasValue => _ctrls.values.any((c) => c.text.trim().isNotEmpty);

  MarketCredential _credentialOf() => MarketCredential(
        type: _m,
        fields: {
          for (final e in _ctrls.entries)
            if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
        },
      );

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final cred = _credentialOf();
    if (cred.isIncomplete) {
      _snack('缺少必填凭证：${cred.missingRequiredLabels.join('、')}');
      return;
    }
    final profile = ref
        .read(appControllerProvider)
        .profiles
        .where((p) => p.packageName == widget.packageName)
        .firstOrNull;
    if (profile == null) {
      _snack('应用配置不存在，可能已被删除');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(appControllerProvider.notifier)
          .saveProfile(profile.withCredential(_m, cred));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack('保存失败: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
        backgroundColor: AppColors.danger,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _m.info;
    final brand = marketColor(_m);
    final cred = _credentialOf();
    final configured = cred.isConfigured;
    final incomplete = cred.isIncomplete;
    final statusPill = configured
        ? const StatusPill(text: '已配置', color: AppColors.success)
        : incomplete
            ? const StatusPill(text: '待完善', color: AppColors.warning)
            : const StatusPill(text: '未配置', color: AppColors.textTertiary);
    final caps = <String>[
      if (info.supportsStatusQuery) '支持状态查询',
      if (info.supportsUploadOnly) '支持仅上传',
    ];
    final capText = caps.isEmpty ? '上传即提交审核' : caps.join(' · ');

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
                child: Row(
                  children: [
                    MarketBadge(_m, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${info.displayName} 配置',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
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
                      onPressed: () => showMarketGuideDialog(context, _m),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: brand.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: brand.withValues(alpha: 0.25)),
                        ),
                        child: const Text(
                          '敏感字段保存在本机沙盒文件；包名配置下仅生效于该市场，留空保存即清除该市场凭证。',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (final f in info.fields) _fieldInput(f),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 20, 14),
                child: Row(
                  children: [
                    const Spacer(),
                    TextButton(
                      onPressed:
                          _saving ? null : () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: const Text('保存'),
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

  Widget _fieldInput(CredentialFieldSpec f) {
    final ctrl = _ctrls[f.key]!;
    final isSecret = f.secret;
    final hiding = _obscure[f.key] ?? isSecret;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        obscureText: isSecret && hiding,
        maxLines: isSecret && hiding ? 1 : (f.multiline ? 3 : 1),
        onChanged: (_) => setState(() {}),
        validator: (v) {
          if (!f.required) return null;
          if (!_hasValue) return null;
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
                  onPressed: () => setState(() => _obscure[f.key] = !hiding),
                )
              : null,
        ),
      ),
    );
  }
}
