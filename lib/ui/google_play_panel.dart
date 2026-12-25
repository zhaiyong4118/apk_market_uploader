import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/market_type.dart';
import '../providers/app_controller.dart';
import '../providers/google_play_controller.dart';
import 'theme.dart';
import 'widgets.dart';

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
            '文件：${current.aab?.fileName ?? current.path?.split(Platform.pathSeparator).last}\n'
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
    final aab = state.aab;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                child: aab == null
                    ? FileDropZone(
                        dragging: _dragging,
                        enabled: !state.busy,
                        onPick: _pick,
                        title: '拖入 AAB 或点击选择文件',
                        dragTitle: '松开以载入 AAB',
                        subtitle: '仅支持 .aab，本地解析包名、版本与应用图标',
                      )
                    : SelectedFileCard(
                        apk: aab,
                        profilePackage: profile?.packageName,
                        kind: 'AAB',
                        dragging: _dragging,
                        busy: state.busy,
                        onChange: _pick,
                        onClear: controller.clearFile,
                        dragHint: '松开以替换当前 AAB',
                        parseFailedText: 'AAB manifest 解析失败，请核对包名与版本信息；Google Play 上传时仍会重新校验。',
                        mismatchAction: '发布到当前配置的应用',
                      ),
              ),
              const SizedBox(height: 20),
              const FieldHeading(title: '更新说明', subtitle: '提交到 Google Play 的版本说明，建议填写'),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('google_play_notes'),
                controller: _notes,
                enabled: !state.busy,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: '本次版本更新内容…',
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: 20),
              const FieldHeading(title: '发布设置', subtitle: '选择目标轨道、说明语言与发布方式'),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _custom ? 'custom' : state.track,
                isExpanded: true,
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
                const SizedBox(height: 12),
                DropdownButtonFormField<bool>(
                  initialValue: state.fraction != null,
                  isExpanded: true,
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
              const SizedBox(height: 14),
              const Text(
                '已有草稿或进行中发布时不自动覆盖。提交可能一并送审 Console 中待审的其他变更；操作期间勿在其他客户端或 Console 修改应用。API 成功不代表审核通过或已上架。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  ModeSelector(
                    uploadOnly: state.uploadOnly,
                    submitLabel: '上传并提交发布',
                    uploadOnlyLabel: '仅上传到草稿',
                    onChanged: state.busy ? null : (v) => controller.configure(uploadOnly: v),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: ready && state.path != null && !state.busy && !_preparing && !state.refreshing && !state.uncertainCommit ? _publish : null,
                    icon: state.busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded, size: 15),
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
                ],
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
