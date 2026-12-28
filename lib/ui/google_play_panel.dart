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
  final _notes = TextEditingController();
  bool _dragging = false;
  bool _preparing = false;

  String get _packageName => ref.read(appControllerProvider).selectedPackageName ?? '';

  String _notesKey(String packageName) => 'google_play_notes_$packageName';

  String _loadNotes() {
    final pkg = _packageName;
    if (pkg.isEmpty) return '';
    return ref.read(prefsProvider).getString(_notesKey(pkg)) ?? '';
  }

  void _saveNotes(String value) {
    final pkg = _packageName;
    if (pkg.isEmpty) return;
    final prefs = ref.read(prefsProvider);
    if (value.isEmpty) {
      prefs.remove(_notesKey(pkg));
    } else {
      prefs.setString(_notesKey(pkg), value);
    }
  }

  @override
  void initState() {
    super.initState();
    _notes.text = _loadNotes();
    ref.listenManual<String?>(
      appControllerProvider.select((s) => s.selectedPackageName),
      (_, __) {
        final text = _loadNotes();
        if (_notes.text != text) _notes.text = text;
      },
    );
  }

  @override
  void dispose() {
    _notes.dispose();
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
    if (_preparing) return;
    setState(() => _preparing = true);
    try {
      await _confirmAndPublish();
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _confirmAndPublish() async {
    final controller = ref.read(googlePlayControllerProvider.notifier);
    final current = ref.read(googlePlayControllerProvider);
    if (!current.uploadOnly) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认 Google Play 正式版发布'),
          content: Text(
            '包名：${current.packageName}\n'
            '文件：${current.aab?.fileName ?? current.path?.split(Platform.pathSeparator).last}\n'
            '轨道：${current.track}（正式版）\n'
            '方式：全量发布\n\n'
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
              onChanged: _saveNotes,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: '本次版本更新内容…',
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              '将直接提交到正式版（production）。已有草稿会被新上传替换；已有进行中或已暂停的发布时不自动覆盖。提交可能一并送审 Console 中待审的其他变更，操作期间勿在其他客户端或 Console 修改应用。API 成功不代表审核通过或已上架。',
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
                        ? '正在查询正式版状态…'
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
    );
  }
}
