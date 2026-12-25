import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/market_type.dart';
import '../providers/app_controller.dart';
import '../providers/google_play_controller.dart';
import 'market_credential_dialog.dart';
import 'theme.dart';

class GooglePlayPanel extends ConsumerStatefulWidget {
  const GooglePlayPanel({super.key, this.active = true});

  final bool active;

  @override
  ConsumerState<GooglePlayPanel> createState() => _GooglePlayPanelState();
}

class _GooglePlayPanelState extends ConsumerState<GooglePlayPanel> {
  final _form = GlobalKey<FormState>();
  final _notes = TextEditingController();
  late final TextEditingController _customTrack;
  late final TextEditingController _language;
  final _percentage = TextEditingController(text: '10');
  bool _dragging = false;
  bool _preparing = false;
  bool _custom = false;
  static const _tracks = {
    'internal': '内部测试',
    'alpha': '封闭测试',
    'beta': '开放测试',
    'production': '正式版',
  };

  @override
  void initState() {
    super.initState();
    final state = ref.read(googlePlayControllerProvider);
    _custom = !_tracks.containsKey(state.track);
    _customTrack = TextEditingController(text: _custom ? state.track : '');
    _language = TextEditingController(text: state.language);
  }

  @override
  void dispose() {
    _notes.dispose();
    _customTrack.dispose();
    _language.dispose();
    _percentage.dispose();
    super.dispose();
  }

  Future<void> _accept(String path) async {
    try {
      await ref.read(googlePlayControllerProvider.notifier).pickAab(path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请选择可读取的 .aab 文件')),
        );
      }
    }
  }

  Future<void> _pick() async {
    final prefs = ref.read(prefsProvider);
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['aab'],
      dialogTitle: '选择 Google Play AAB',
      initialDirectory: prefs.getString('last_aab_dir'),
    );
    final path = result?.files.firstOrNull?.path;
    if (path == null || !mounted) return;
    await prefs.setString('last_aab_dir', File(path).parent.path);
    if (mounted) await _accept(path);
  }

  Future<void> _publish() async {
    if (_preparing || !(_form.currentState?.validate() ?? false)) return;
    setState(() => _preparing = true);
    try {
      await _confirmAndPublish();
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _confirmAndPublish() async {
    final controller = ref.read(googlePlayControllerProvider.notifier);
    if (_custom) {
      await controller.configure(track: _customTrack.text.trim());
      if (!mounted) return;
    }
    await controller.configure(language: _language.text.trim());
    if (!mounted) return;
    final configured = ref.read(googlePlayControllerProvider);
    if (configured.track == 'production' && configured.fraction != null && !configured.uploadOnly) {
      await controller.configure(fraction: double.parse(_percentage.text) / 100);
    } else if (configured.track != 'production') {
      await controller.configure(clearFraction: true);
    }
    if (!mounted) return;
    final current = ref.read(googlePlayControllerProvider);
    if (current.track == 'production' && !current.uploadOnly) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认 Google Play 正式版发布'),
          content: Text(
            '包名：${current.packageName}\n'
            '文件：${current.path?.split(Platform.pathSeparator).last}\n'
            '轨道：production\n'
            '方式：${current.fraction == null ? '全量发布' : '分阶段 ${(current.fraction! * 100).toStringAsFixed(2)}%'}\n\n'
            '这会提交正式版变更，且可能一并提交 Play Console 中待送审的其他变更；审核和实际上架由 Google Play 决定。',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认提交正式版')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await controller.publish(_notes.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(googlePlayControllerProvider);
    final app = ref.watch(appControllerProvider);
    final controller = ref.read(googlePlayControllerProvider.notifier);
    final profile = app.selectedProfile;
    final credential = profile?.credential(MarketType.googlePlay);
    final ready = credential?.isConfigured ?? false;
    final filename = state.path?.split(Platform.pathSeparator).last;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!ready)
                OutlinedButton.icon(
                  onPressed: profile == null || app.publishing
                      ? null
                      : () => showMarketCredentialDialog(
                          context,
                          ref,
                          packageName: profile.packageName,
                          market: MarketType.googlePlay,
                          initial: credential?.fields ?? {},
                        ),
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('配置 Google Play 服务账号'),
                ),
              DropTarget(
                onDragEntered: state.busy || !widget.active ? null : (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: state.busy || !widget.active
                    ? null
                    : (detail) {
                        setState(() => _dragging = false);
                        final paths = detail.files.map((f) => f.path).toList();
                        if (paths.isNotEmpty) {
                          _accept(
                            paths.firstWhere(
                              (p) => p.toLowerCase().endsWith('.aab'),
                              orElse: () => paths.first,
                            ),
                          );
                        }
                      },
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: _dragging ? AppColors.primarySoft : AppColors.surfaceMuted,
                    border: Border.all(color: _dragging ? AppColors.primary : AppColors.borderStrong),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.android, color: AppColors.primary),
                      const SizedBox(height: 8),
                      Text(filename ?? '拖入 AAB 文件，或点击选择', textAlign: TextAlign.center),
                      if (state.size != null) Text('${(state.size! / 1024 / 1024).toStringAsFixed(2)} MB', style: const TextStyle(color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      const Text(
                        '仅支持 AAB；版本与包名由 Google Play 校验，本地不解析元信息',
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(onPressed: state.busy ? null : _pick, child: Text(filename == null ? '选择 AAB' : '更换 AAB')),
                          if (filename != null) TextButton(onPressed: state.busy ? null : controller.clearFile, child: const Text('移除')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _notes,
                enabled: !state.busy,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Google Play 更新说明', hintText: '本次版本更新内容…'),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                initialValue: _custom ? 'custom' : state.track,
                decoration: const InputDecoration(labelText: '目标轨道'),
                items: [
                  for (final track in _tracks.entries) DropdownMenuItem(value: track.key, child: Text('${track.value}（${track.key}）')),
                  const DropdownMenuItem(value: 'custom', child: Text('自定义已有封闭测试轨道')),
                ],
                onChanged: state.busy || state.refreshing
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _custom = value == 'custom');
                        if (value != 'custom') {
                          controller.configure(track: value);
                        } else if (_customTrack.text.trim().isNotEmpty) {
                          controller.configure(track: _customTrack.text.trim());
                        }
                      },
              ),
              if (_custom) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _customTrack,
                  enabled: !state.busy && !state.refreshing,
                  decoration: const InputDecoration(labelText: '已有轨道 ID', hintText: '填写 Play Console 轨道 ID，而非显示名称'),
                  validator: (value) => value == null || value.trim().isEmpty ? '请填写已有轨道 ID' : null,
                  onFieldSubmitted: (value) => controller.configure(track: value),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: state.busy || state.refreshing
                        ? null
                        : () {
                            if (_customTrack.text.trim().isNotEmpty) controller.configure(track: _customTrack.text);
                          },
                    child: const Text('应用轨道并查询'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _language,
                enabled: !state.busy,
                decoration: const InputDecoration(labelText: '更新说明语言', hintText: 'zh-CN'),
                validator: (value) => RegExp(r'^[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*$').hasMatch(value?.trim() ?? '') ? null : '请输入有效语言标记，例如 zh-CN',
                onChanged: (value) => controller.configure(language: value),
              ),
              if (state.track == 'production') ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<bool>(
                  initialValue: state.fraction != null,
                  decoration: const InputDecoration(labelText: '正式版发布方式'),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('全量发布')),
                    DropdownMenuItem(value: true, child: Text('分阶段发布')),
                  ],
                  onChanged: state.busy || state.uploadOnly
                      ? null
                      : (staged) => controller.configure(
                          fraction: staged == true ? 0.1 : null,
                          clearFraction: staged != true,
                        ),
                ),
                if (state.fraction != null && !state.uploadOnly) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _percentage,
                    enabled: !state.busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '发布比例（%）'),
                    validator: (value) {
                      final n = double.tryParse(value ?? '');
                      return n != null && n.isFinite && n > 0 && n < 100 ? null : '比例必须大于 0、小于 100';
                    },
                  ),
                ],
              ],
              const SizedBox(height: 18),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('上传并提交发布')),
                  ButtonSegment(value: true, label: Text('仅上传到草稿')),
                ],
                selected: {state.uploadOnly},
                onSelectionChanged: state.busy ? null : (values) => controller.configure(uploadOnly: values.single),
              ),
              const SizedBox(height: 12),
              const Text(
                '已有草稿或进行中发布时不自动覆盖。提交可能一并送审 Console 中待审的其他变更；操作期间勿在其他客户端或 Console 修改应用。API 成功不代表审核通过或已上架。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: ready && state.path != null && !state.busy && !_preparing && !state.refreshing && !state.uncertainCommit ? _publish : null,
                icon: state.busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(
                  state.busy
                      ? '正在上传/提交…'
                      : state.refreshing
                      ? '正在查询目标轨道…'
                      : state.uploadOnly
                      ? '上传 AAB 并保存草稿'
                      : '上传 AAB 并提交发布',
                ),
              ),
              if (state.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SelectableText(state.message!, style: TextStyle(color: state.failed ? AppColors.danger : AppColors.textSecondary, fontSize: 12, height: 1.5)),
                ),
              if (state.uncertainCommit)
                TextButton(
                  onPressed: controller.acknowledgeCommitChecked,
                  child: const Text('已在 Play Console 核实提交结果，解除重试锁定'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
