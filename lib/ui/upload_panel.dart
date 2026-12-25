import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/apk_info.dart';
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
    final selectedCount = state.uploadableSelectedMarkets.length;
    final canBulkToggle =
        state.selectableMarkets.isNotEmpty && !state.uploading;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                profilePackage: profile?.packageName,
                onChange: _pickFile,
                onClear: controller.clearApk,
              ),
            const SizedBox(height: 20),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '更新说明',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(width: 8),
                Text(
                  '提交审核时作为版本描述，建议填写',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _desc,
              minLines: 3,
              maxLines: 6,
              onChanged: controller.setUpdateDesc,
              decoration: const InputDecoration(
                hintText: '本次版本更新内容…',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textTertiary),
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
                  onTap:
                      canBulkToggle ? controller.invertMarketSelection : null,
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
                _ModeSelector(
                  uploadOnly: state.uploadOnly,
                  onChanged:
                      state.uploading ? null : controller.setUploadOnly,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: state.canUpload && !state.uploading
                      ? () => _start(controller)
                      : null,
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
                    state.uploading
                        ? '上传中…'
                        : (state.uploadOnly ? '开始上传' : '上传并提交审核'),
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
    return DropTarget(
      onDragEntered: (_) => onDragging(true),
      onDragExited: (_) => onDragging(false),
      onDragDone: onAccept,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          hoverColor: AppColors.primarySoft.withValues(alpha: 0.55),
          onTap: onPick,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 138,
            width: double.infinity,
            decoration: BoxDecoration(
              color: dragging ? AppColors.primarySoft : AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dragging ? AppColors.primary : AppColors.borderStrong,
                width: dragging ? 1.6 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    dragging ? Icons.file_download_outlined : Icons.upload_file,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  dragging ? '松开以载入 APK' : '拖入 APK 或点击选择文件',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  '仅支持 .apk，本地解析包名与版本',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ApkInfoCard extends StatelessWidget {
  const _ApkInfoCard({
    required this.apk,
    required this.profilePackage,
    required this.onChange,
    required this.onClear,
  });

  final ApkInfo apk;
  final String? profilePackage;
  final VoidCallback onChange;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final mismatch = apk.packageName != null &&
        profilePackage != null &&
        apk.packageName != profilePackage;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.android,
                    size: 20, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      apk.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${apk.displaySize} · ${apk.versionName ?? '未知版本'}',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onChange,
                icon: const Icon(Icons.swap_horiz, size: 15),
                label: const Text('更换'),
              ),
              IconButton(
                tooltip: '移除',
                icon: const Icon(Icons.close, size: 16),
                onPressed: onClear,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  flex: 5,
                  child: _MetaBox(label: '包名', value: apk.packageName)),
              const SizedBox(width: 8),
              Expanded(
                  flex: 3,
                  child: _MetaBox(label: 'versionName', value: apk.versionName)),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _MetaBox(
                  label: 'versionCode',
                  value: apk.versionCode?.toString(),
                ),
              ),
            ],
          ),
          if (apk.parseFailed)
            _Banner(
              color: AppColors.danger,
              icon: Icons.error_outline,
              text: 'AndroidManifest 解析失败，请手动核对包名与版本信息。',
            ),
          if (mismatch)
            _Banner(
              color: AppColors.warning,
              icon: Icons.warning_amber_rounded,
              text:
                  'APK 包名（${apk.packageName}）与当前配置（$profilePackage）不一致，仍会上传到当前配置的市场。',
            ),
        ],
      ),
    );
  }
}

class _MetaBox extends StatelessWidget {
  const _MetaBox({required this.label, required this.value});
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final v = (value == null || value!.isEmpty) ? '—' : value!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 3),
          Text(
            v,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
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
    return LayoutBuilder(builder: (context, c) {
      const spacing = 10.0;
      final cols = c.maxWidth >= 980 ? 5 : (c.maxWidth >= 640 ? 3 : 2);
      final w = (c.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final m in kAllMarkets)
            SizedBox(
              width: w,
              child: _MarketTile(
                market: m,
                credential: profile?.credential(m),
                selected: selected.contains(m),
                uploadOnly: uploadOnly,
                onToggle: (v) => onToggle(m, v),
                onConfigure: () => onConfigure(m),
              ),
            ),
        ],
      );
    });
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

    final String detail;
    Color detailColor = AppColors.textTertiary;
    if (incomplete) {
      detail = '缺少 ${missing.join('、')}';
      detailColor = AppColors.warning;
    } else if (!configured) {
      detail = '未配置 · 点击配置';
    } else if (disabledByMode) {
      detail = '不支持仅上传';
    } else {
      detail = isSelected ? '将上传至该市场' : '点击选择';
      if (isSelected) detailColor = AppColors.primary;
    }

    final VoidCallback? onTap = usable
        ? () => onToggle(!isSelected)
        : (!configured && !disabledByMode ? onConfigure : null);

    return Tooltip(
      message: !configured
          ? (incomplete ? '补全凭证后可选择' : '启用并填写凭证后可选择')
          : (disabledByMode ? '该市场不支持仅上传' : market.displayName),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primarySoft
                  : (usable ? AppColors.surface : AppColors.surfaceMuted),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isSelected ? AppColors.primary : AppColors.border,
                width: isSelected ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Opacity(
                  opacity: usable || incomplete ? 1 : 0.55,
                  child: MarketBadge(market, size: 28),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        market.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: usable
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: detailColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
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
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.primary : Colors.transparent,
        border: Border.all(
          color: selected
              ? AppColors.primary
              : (usable ? AppColors.borderStrong : AppColors.border),
          width: 1.5,
        ),
      ),
      child: selected
          ? const Icon(Icons.check, size: 12, color: Colors.white)
          : null,
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.uploadOnly, required this.onChanged});

  final bool uploadOnly;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onChanged == null ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _segment(
              label: '上传并提交审核',
              selected: !uploadOnly,
              onTap: onChanged == null ? null : () => onChanged!(false),
            ),
            _segment(
              label: '仅上传不提审',
              selected: uploadOnly,
              onTap: onChanged == null ? null : () => onChanged!(true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segment({
    required String label,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.border : Colors.transparent,
          ),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task});
  final UploadTask task;

  @override
  Widget build(BuildContext context) {
    final failed = task.state == UploadState.failed;
    final running = task.state == UploadState.uploading ||
        task.state == UploadState.submitting;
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
      UploadState.success =>
        const Icon(Icons.check_circle, size: 16, color: AppColors.success),
      UploadState.failed =>
        const Icon(Icons.error, size: 16, color: AppColors.danger),
      UploadState.idle => const Icon(Icons.radio_button_unchecked,
          size: 16, color: AppColors.textTertiary),
      UploadState.uploaded => const Icon(Icons.check_circle_outline,
          size: 16, color: AppColors.primary),
      UploadState.uploading || UploadState.submitting => const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
    };
  }
}
