import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../models/upload_task.dart';
import '../providers/app_controller.dart';
import 'market_credential_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

/// 上传面板:拖拽/选择 APK + 更新说明 + 选择市场与模式 + 上传进度。
class UploadPanel extends ConsumerStatefulWidget {
  const UploadPanel({super.key, this.active = true});

  final bool active;

  @override
  ConsumerState<UploadPanel> createState() => _UploadPanelState();
}

class _UploadPanelState extends ConsumerState<UploadPanel> {
  static const _kLastApkDir = 'last_apk_dir';

  final TextEditingController _desc = TextEditingController();
  bool _dragging = false;

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final prefs = ref.read(prefsProvider);
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['apk'],
      dialogTitle: '选择 APK',
      initialDirectory: prefs.getString(_kLastApkDir),
    );
    final path = result?.files.firstOrNull?.path;
    if (path != null) {
      await prefs.setString(_kLastApkDir, File(path).parent.path);
      await ref.read(appControllerProvider.notifier).pickApk(path);
    }
  }

  Future<void> _acceptDrops(DropDoneDetails detail) async {
    if (!widget.active) return;
    final paths = detail.files.map((e) => e.path).toList(growable: false);
    if (paths.isEmpty) return;
    final apk = paths.firstWhere(
      (p) => p.toLowerCase().endsWith('.apk'),
      orElse: () => paths.first,
    );
    if (!apk.toLowerCase().endsWith('.apk')) {
      _snack('此栏仅接收 APK；AAB 请使用下方 Google Play 发布栏');
      return;
    }
    if (File(apk).existsSync()) {
      await ref.read(appControllerProvider.notifier).pickApk(apk);
    } else {
      _snack('文件不存在: $apk');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final profile = state.selectedProfile;
    final selectedCount = state.uploadableSelectedMarkets.length;
    final canBulkToggle = state.selectableMarkets.isNotEmpty && !state.uploading;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropTarget(
              onDragEntered: (_) {
                if (widget.active) setState(() => _dragging = true);
              },
              onDragExited: (_) => setState(() => _dragging = false),
              onDragDone: (d) {
                if (_dragging) setState(() => _dragging = false);
                _acceptDrops(d);
              },
              child: state.apk == null
                  ? FileDropZone(
                      dragging: _dragging,
                      onPick: _pickFile,
                      title: '拖入 APK 或点击选择文件',
                      dragTitle: '松开以载入 APK',
                      subtitle: '仅支持 .apk，本地解析包名与版本',
                    )
                  : SelectedFileCard(
                      apk: state.apk!,
                      profilePackage: profile?.packageName,
                      kind: 'APK',
                      dragging: _dragging,
                      onChange: _pickFile,
                      onClear: controller.clearApk,
                      dragHint: '松开以替换当前 APK',
                      parseFailedText: 'AndroidManifest 解析失败，请手动核对包名与版本信息。',
                      mismatchAction: '上传到当前配置的市场',
                    ),
            ),
            const SizedBox(height: 20),
            const FieldHeading(title: '更新说明', subtitle: '提交审核时作为版本描述，建议填写'),
            const SizedBox(height: 8),
            TextField(
              controller: _desc,
              minLines: 4,
              maxLines: 8,
              onChanged: controller.setUpdateDesc,
              decoration: const InputDecoration(
                hintText: '本次版本更新内容…',
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Text(
                  '发布市场',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '已选 $selectedCount 个',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                ),
                const Spacer(),
                _BulkAction(
                  icon: Icons.done_all,
                  label: '全选',
                  onTap: canBulkToggle ? controller.selectAllMarkets : null,
                ),
                const SizedBox(width: 4),
                _BulkAction(
                  icon: Icons.flip_to_back,
                  label: '反选',
                  onTap: canBulkToggle ? controller.invertMarketSelection : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            _MarketPicker(
              profile: profile,
              selected: state.selectedMarkets,
              uploadOnly: state.uploadOnly,
              onToggle: controller.toggleMarket,
              onConfigure: (m) {
                if (profile == null) return;
                showMarketCredentialDialog(
                  context,
                  ref,
                  packageName: profile.packageName,
                  market: m,
                  initial: profile.credential(m).fields,
                );
              },
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                ModeSelector(
                  uploadOnly: state.uploadOnly,
                  submitLabel: '上传并提交审核',
                  uploadOnlyLabel: '仅上传不提审',
                  onChanged: state.uploading ? null : controller.setUploadOnly,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: state.canUpload && !state.uploading ? () => _start(controller) : null,
                  icon: state.uploading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 15),
                  label: Text(
                    state.uploading ? '上传中…' : (state.uploadOnly ? '开始上传' : '上传并提交审核'),
                  ),
                ),
              ],
            ),
            if (state.tasks.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Divider(height: 1),
              const SizedBox(height: 16),
              const Text(
                '上传进度',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final t in state.tasks.values) _TaskRow(task: t),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _start(AppController controller) async {
    if (_desc.text != ref.read(appControllerProvider).updateDesc) {
      controller.setUpdateDesc(_desc.text);
    }
    await controller.startUpload();
  }
}

class _BulkAction extends StatelessWidget {
  const _BulkAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = enabled ? AppColors.textSecondary : AppColors.textTertiary;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarketPicker extends StatelessWidget {
  const _MarketPicker({
    required this.profile,
    required this.selected,
    required this.uploadOnly,
    required this.onToggle,
    required this.onConfigure,
  });

  final AppProfile? profile;
  final Set<MarketType> selected;
  final bool uploadOnly;
  final void Function(MarketType, bool) onToggle;
  final void Function(MarketType) onConfigure;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final m in kApkMarkets)
          _MarketTile(
            market: m,
            credential: profile?.credential(m),
            selected: selected.contains(m),
            uploadOnly: uploadOnly,
            onToggle: (v) => onToggle(m, v),
            onConfigure: () => onConfigure(m),
          ),
      ],
    );
  }
}

class _MarketTile extends StatelessWidget {
  const _MarketTile({
    required this.market,
    required this.credential,
    required this.selected,
    required this.uploadOnly,
    required this.onToggle,
    required this.onConfigure,
  });

  final MarketType market;
  final MarketCredential? credential;
  final bool selected;
  final bool uploadOnly;
  final ValueChanged<bool> onToggle;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final configured = credential?.isConfigured == true;
    final incomplete = credential?.isIncomplete == true;
    final missing = credential?.missingRequiredLabels ?? const <String>[];
    final disabledByMode = uploadOnly && !market.info.supportsUploadOnly;
    final usable = configured && !disabledByMode;
    final isSelected = selected && usable;

    final VoidCallback? onTap = usable ? () => onToggle(!isSelected) : (!configured && !disabledByMode ? onConfigure : null);

    final String tip;
    if (incomplete) {
      tip = '缺少 ${missing.join('、')}，补全后可选择';
    } else if (!configured) {
      tip = '未配置凭证，点击配置';
    } else if (disabledByMode) {
      tip = '该市场不支持仅上传';
    } else {
      tip = '${market.displayName} · ${isSelected ? '已选择' : '点击选择'}';
    }

    return Tooltip(
      message: tip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.primarySoft : (usable ? AppColors.surface : AppColors.surfaceMuted),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: isSelected ? AppColors.primary : (incomplete ? AppColors.warning.withValues(alpha: 0.6) : AppColors.border),
                width: isSelected ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: usable || incomplete ? 1 : 0.55,
                  child: MarketBadge(market, size: 20),
                ),
                const SizedBox(width: 6),
                Text(
                  market.shortName,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: usable ? AppColors.textPrimary : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                _CheckMark(selected: isSelected, usable: usable),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.selected, required this.usable});
  final bool selected;
  final bool usable;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.primary : Colors.transparent,
        border: Border.all(
          color: selected ? AppColors.primary : (usable ? AppColors.borderStrong : AppColors.border),
          width: 1.5,
        ),
      ),
      child: selected ? const Icon(Icons.check, size: 11, color: Colors.white) : null,
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task});
  final UploadTask task;

  @override
  Widget build(BuildContext context) {
    final failed = task.state == UploadState.failed;
    final running = task.state == UploadState.uploading || task.state == UploadState.submitting;
    final msg = task.message ?? task.state.label;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          MarketBadge(task.market, size: 24),
          const SizedBox(width: 8),
          SizedBox(
            width: 96,
            child: Text(
              task.market.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _StateIcon(state: task.state),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: msg,
              child: Text(
                msg,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: failed ? AppColors.danger : AppColors.textSecondary,
                ),
              ),
            ),
          ),
          if (running) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 76,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: task.progress,
                  minHeight: 4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({required this.state});
  final UploadState state;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      UploadState.success => const Icon(Icons.check_circle, size: 16, color: AppColors.success),
      UploadState.failed => const Icon(Icons.error, size: 16, color: AppColors.danger),
      UploadState.idle => const Icon(Icons.radio_button_unchecked, size: 16, color: AppColors.textTertiary),
      UploadState.uploaded => const Icon(Icons.check_circle_outline, size: 16, color: AppColors.primary),
      UploadState.uploading || UploadState.submitting => const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    };
  }
}
