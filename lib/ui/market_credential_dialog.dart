import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../markets/signing/xiaomi_signer.dart';
import '../markets/google_play_publisher.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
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
  ConsumerState<_MarketCredentialDialog> createState() => _MarketCredentialDialogState();
}

class _MarketCredentialDialogState extends ConsumerState<_MarketCredentialDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _ctrls;
  final Map<String, bool> _obscure = {};
  final Set<String> _dropHover = {};
  bool _saving = false;

  MarketType get _m => widget.market;

  @override
  void initState() {
    super.initState();
    _ctrls = {
      for (final f in _m.info.fields) f.key: TextEditingController(text: widget.initial[f.key] ?? ''),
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
        if (e.value.text.trim().isNotEmpty) e.key: _normalizeField(e.key, e.value.text.trim()),
    },
  );

  /// 支持拖入文件的字段(如小米公钥)保存前统一规范化。
  String _normalizeField(String key, String value) {
    if (_m == MarketType.xiaomi && key == 'privateKey') {
      // 私钥为单行字符串，去掉误粘贴的换行/制表符。
      return value.replaceAll(RegExp(r'[\r\n\t]+'), '').trim();
    }
    final spec = _m.info.fields.where((f) => f.key == key).firstOrNull;
    if (spec?.fileDrop != true) return value;
    try {
      return XiaomiSigner.normalizePublicKeyPem(value);
    } catch (_) {
      return value;
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final cred = _credentialOf();
    if (_m == MarketType.googlePlay && cred.hasAnyValue) {
      try {
        GooglePlayPublisher.validateServiceAccountJson(cred.fields['serviceAccountJson'] ?? '');
      } catch (e) {
        _snack(e.toString());
        return;
      }
    }
    if (cred.isIncomplete) {
      _snack('缺少必填凭证：${cred.missingRequiredLabels.join('、')}');
      return;
    }
    final profile = ref.read(appControllerProvider).profiles.where((p) => p.packageName == widget.packageName).firstOrNull;
    if (profile == null) {
      _snack('应用配置不存在，可能已被删除');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(appControllerProvider.notifier).saveProfile(profile.withCredential(_m, cred));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack('保存失败: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg, {bool error = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: Duration(seconds: error ? 3 : 2),
        backgroundColor: error ? AppColors.danger : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _m.info;
    if (!info.supportsApi) return _noticeDialog(context, info);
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
                            style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    statusPill,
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
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: brand.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: brand.withValues(alpha: 0.25)),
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
                      if (_m == MarketType.googlePlay) ...[
                        TextButton.icon(
                          onPressed: _saving ? null : _pickServiceAccount,
                          icon: const Icon(Icons.file_open_outlined, size: 16),
                          label: const Text('导入服务账号 JSON'),
                        ),
                        _serviceAccountHint(),
                      ],
                      for (final f in info.fields) _fieldInput(f),
                      _guideSection(info),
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
                      onPressed: _saving ? null : () => Navigator.pop(context),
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

  /// 无 API 市场的说明弹窗:不提供配置项，仅展示说明与后台入口。
  Widget _noticeDialog(BuildContext context, MarketInfo info) {
    final brand = marketColor(_m);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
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
                          info.displayName,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          '暂未开放 API · 仅支持后台手动发布',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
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
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: brand.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: brand.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    info.apiNotice,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.55,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 20, 14),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: () => _openUrl(info.consoleUrlBuilder(widget.packageName)),
                    icon: const Icon(Icons.open_in_new, size: 15),
                    label: const Text('打开后台'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _guideSection(MarketInfo info) {
    if (info.guideSteps.isEmpty && info.guidePitfalls.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 20),
        Row(
          children: [
            const Text(
              '配置指引',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const Spacer(),
            if (info.guideUrl.isNotEmpty)
              TextButton.icon(
                onPressed: () => _openUrl(info.guideUrl),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('官方文档', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < info.guideSteps.length; i++) _stepRow(i + 1, info.guideSteps[i]),
        if (info.guidePitfalls.isNotEmpty) ...[
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 14, color: AppColors.warning),
                    SizedBox(width: 5),
                    Text(
                      '避坑提示',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final p in info.guidePitfalls)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Text('•', style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.warning)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            p,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _stepRow(int n, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$n',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                height: 1,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickServiceAccount() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      dialogTitle: '选择 Google 服务账号 JSON',
    );
    final path = result?.files.firstOrNull?.path;
    if (path == null) return;
    try {
      if (await File(path).length() > 1024 * 1024) {
        throw const GooglePlayPublisherException('服务账号 JSON 文件过大');
      }
      final json = await File(path).readAsString();
      GooglePlayPublisher.validateServiceAccountJson(json);
      if (!mounted) return;
      setState(() => _ctrls['serviceAccountJson']!.text = json);
    } catch (_) {
      _snack('无法导入，请选择有效的 Google 服务账号 JSON 密钥文件');
    }
  }

  /// 从已填写的服务账号 JSON 中提取 client_email，便于到 Play Console 授权。
  Widget _serviceAccountHint() {
    final raw = _ctrls['serviceAccountJson']?.text.trim() ?? '';
    if (raw.isEmpty) return const SizedBox.shrink();
    String? email;
    try {
      email = GooglePlayPublisher.validateServiceAccountJson(raw).email;
    } catch (_) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.primarySoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Text(
        '服务账号邮箱：$email\n需在 Play Console「用户和权限」邀请此邮箱并授予对应应用的发布权限，否则查询/上传会报「权限不足」。',
        style: const TextStyle(fontSize: 11.5, height: 1.45, color: AppColors.textSecondary),
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _fieldInput(CredentialFieldSpec f) {
    final field = _textField(f);
    final content = f.fileDrop
        ? DropTarget(
            onDragEntered: (_) => setState(() => _dropHover.add(f.key)),
            onDragExited: (_) => setState(() => _dropHover.remove(f.key)),
            onDragDone: (d) => _loadKeyFile(f, d),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: _dropHover.contains(f.key) ? AppColors.primary : Colors.transparent,
                  width: 1.4,
                ),
              ),
              child: field,
            ),
          )
        : field;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: content,
    );
  }

  Future<void> _loadKeyFile(
    CredentialFieldSpec f,
    DropDoneDetails detail,
  ) async {
    setState(() => _dropHover.remove(f.key));
    final path = detail.files.firstOrNull?.path;
    if (path == null) return;
    try {
      final bytes = await File(path).readAsBytes();
      final pem = XiaomiSigner.normalizePublicKeyFile(bytes);
      if (!mounted) return;
      _ctrls[f.key]!.text = pem;
      _obscure[f.key] = false;
      setState(() {});
      _snack('已解析公钥文件：${path.split('/').last}', error: false);
    } catch (e) {
      _snack(
        e is FormatException ? '公钥文件解析失败: ${e.message}' : '读取公钥文件失败: $e',
      );
    }
  }

  Widget _textField(CredentialFieldSpec f) {
    final ctrl = _ctrls[f.key]!;
    final isSecret = f.secret;
    final hiding = _obscure[f.key] ?? isSecret;
    return TextFormField(
      controller: ctrl,
      obscureText: isSecret && hiding,
      maxLines: isSecret && hiding ? 1 : (f.multiline ? 3 : 1),
      onChanged: (_) => setState(() {}),
      validator: (v) {
        if (!f.required) return null;
        if (!_hasValue) return null;
        final s = v?.trim() ?? '';
        if (s.isEmpty) return '请填写 ${f.label}';
        if (f.email && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) {
          return '请填写邮箱，如 dev@example.com';
        }
        if (f.fileDrop) {
          try {
            XiaomiSigner.normalizePublicKeyPem(s);
          } on FormatException {
            return '公钥格式无法识别，请拖入 .cer 公钥文件或粘贴完整 PEM 公钥';
          }
        }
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
                onPressed: () => setState(() => _obscure[f.key] = !hiding),
              )
            : null,
      ),
    );
  }
}
