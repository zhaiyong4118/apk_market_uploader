import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/apk_info.dart';
import '../models/app_profile.dart';
import '../models/market_type.dart';
import '../models/upload_task.dart';
import '../providers/app_controller.dart';

/// 上传面板(c/d):拖拽/选择 APK + 更新说明 + 勾选市场 + 上传。
class UploadPanel extends ConsumerStatefulWidget {
  const UploadPanel({super.key});

  @override
  ConsumerState<UploadPanel> createState() => _UploadPanelState();
}

class _UploadPanelState extends ConsumerState<UploadPanel> {
  final TextEditingController _desc = TextEditingController();
  bool _dragging = false;

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['apk'],
      dialogTitle: '选择 APK',
    );
    final path = result?.files.firstOrNull?.path;
    if (path != null) {
      await ref.read(appControllerProvider.notifier).pickApk(path);
    }
  }

  Future<void> _acceptDrops(DropDoneDetails detail) async {
    final paths = detail.files.map((e) => e.path).toList(growable: false);
    if (paths.isEmpty) return;
    final apk = paths.firstWhere(
      (p) => p.toLowerCase().endsWith('.apk'),
      orElse: () => paths.first,
    );
    if (File(apk).existsSync()) {
      await ref.read(appControllerProvider.notifier).pickApk(apk);
    } else {
      _snack('文件不存在: $apk');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final profile = state.selectedProfile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('上传', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (state.apk == null)
          _DropZone(
            dragging: _dragging,
            onDragging: (v) => setState(() => _dragging = v),
            onAccept: _acceptDrops,
            onPick: _pickFile,
          )
        else
          _ApkInfoCard(
            apk: state.apk!,
            onChange: _pickFile,
            onClear: controller.clearApk,
          ),
        const SizedBox(height: 16),
        SizedBox(
          height: 92,
          child: TextField(
            controller: _desc,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            onChanged: controller.setUpdateDesc,
            decoration: const InputDecoration(
              labelText: '更新说明 / 版本描述',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _MarketPicker(
          profile: profile,
          selected: state.selectedMarkets,
          uploadOnly: state.uploadOnly,
          onToggle: controller.toggleMarket,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Switch(
              value: state.uploadOnly,
              onChanged: state.uploading ? null : controller.setUploadOnly,
            ),
            const Text('仅上传不提审'),
            const Spacer(),
            OutlinedButton(
              onPressed: state.canUpload && !state.uploadOnly
                  ? () => _start(controller)
                  : null,
              child: const Text('上传并提交审核'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: state.canUpload && state.uploadOnly
                  ? () => _start(controller)
                  : null,
              child: const Text('开始上传'),
            ),
          ],
        ),
        if (state.tasks.isNotEmpty) ...[
          const SizedBox(height: 12),
          _TaskList(tasks: state.tasks),
        ],
      ],
    );
  }

  Future<void> _start(AppController controller) async {
    if (_desc.text != ref.read(appControllerProvider).updateDesc) {
      controller.setUpdateDesc(_desc.text);
    }
    await controller.startUpload();
  }
}

class _DropZone extends StatelessWidget {
  const _DropZone({
    required this.dragging,
    required this.onDragging,
    required this.onAccept,
    required this.onPick,
  });

  final bool dragging;
  final ValueChanged<bool> onDragging;
  final void Function(DropDoneDetails) onAccept;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DropTarget(
      onDragEntered: (_) => onDragging(true),
      onDragExited: (_) => onDragging(false),
      onDragDone: onAccept,
      child: InkWell(
        onTap: onPick,
        child: Container(
          height: 120,
          decoration: BoxDecoration(
            color: dragging ? scheme.primaryContainer : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: dragging ? scheme.primary : scheme.outlineVariant,
              width: dragging ? 2 : 1,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.upload_file, size: 32, color: scheme.primary),
              const SizedBox(height: 8),
              const Text('拖拽 APK 到此处，或点击选择文件'),
              Text('仅支持 .apk', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApkInfoCard extends StatelessWidget {
  const _ApkInfoCard({
    required this.apk,
    required this.onChange,
    required this.onClear,
  });

  final ApkInfo apk;
  final VoidCallback onChange;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.android, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(apk.fileName,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall),
                ),
                Text(apk.displaySize, style: theme.textTheme.bodySmall),
                TextButton(onPressed: onChange, child: const Text('更换')),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClear,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _kv(theme, '包名', apk.packageName),
                _kv(theme, 'versionName', apk.versionName),
                _kv(theme, 'versionCode', apk.versionCode?.toString()),
              ],
            ),
            if (apk.parseFailed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'AndroidManifest 解析失败，请手动核对包名/版本。',
                  style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _kv(ThemeData theme, String k, String? v) => Text.rich(
        TextSpan(
          children: [
            TextSpan(
                text: '$k  ',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Colors.grey)),
            TextSpan(
                text: (v == null || v.isEmpty) ? '—' : v,
                style: theme.textTheme.bodyMedium),
          ],
        ),
      );
}

class _MarketPicker extends StatelessWidget {
  const _MarketPicker({
    required this.profile,
    required this.selected,
    required this.uploadOnly,
    required this.onToggle,
  });

  final AppProfile? profile;
  final Set<MarketType> selected;
  final bool uploadOnly;
  final void Function(MarketType, bool) onToggle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final m in kAllMarkets)
          Builder(builder: (context) {
            final cred = profile?.credential(m);
            final configured = cred?.isConfigured ?? false;
            final disabledByMode = uploadOnly && !m.info.supportsUploadOnly;
            final usable = configured && !disabledByMode;
            return Tooltip(
              message: !configured
                  ? '未配置凭证'
                  : disabledByMode
                      ? '该市场不支持仅上传'
                      : m.displayName,
              child: FilterChip(
                selected: selected.contains(m) && usable,
                showCheckmark: true,
                onSelected: usable ? (v) => onToggle(m, v) : null,
                label: Text(m.displayName),
              ),
            );
          }),
      ],
    );
  }
}

class _TaskList extends StatelessWidget {
  const _TaskList({required this.tasks});
  final Map<MarketType, UploadTask> tasks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('上传进度', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        for (final t in tasks.values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  child: Text(t.market.displayName,
                      overflow: TextOverflow.ellipsis),
                ),
                _StateIcon(state: t.state),
                const SizedBox(width: 8),
                Expanded(child: Text(t.message ?? t.state.label)),
                if (t.state == UploadState.uploading ||
                    t.state == UploadState.submitting)
                  SizedBox(
                    width: 60,
                    child: LinearProgressIndicator(value: t.progress),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({required this.state});
  final UploadState state;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (state) {
      UploadState.success => (Icons.check_circle, Colors.green),
      UploadState.failed => (Icons.error, Colors.redAccent),
      UploadState.idle => (Icons.radio_button_unchecked, Colors.grey),
      _ => (Icons.pending, Colors.orange),
    };
    return Icon(icon, size: 18, color: color);
  }
}
