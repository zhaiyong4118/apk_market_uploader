import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../models/apk_info.dart';
import '../models/market_type.dart';
import '../models/upload_task.dart';
import 'theme.dart';

/// 市场品牌色。
Color marketColor(MarketType m) => switch (m) {
  MarketType.huawei => const Color(0xFFD7282F),
  MarketType.xiaomi => const Color(0xFFFF6900),
  MarketType.oppo => const Color(0xFF009B4D),
  MarketType.vivo => const Color(0xFF415FFF),
  MarketType.honor => const Color(0xFF0F62FE),
  MarketType.tencent => const Color(0xFF12B7F5),
  MarketType.googlePlay => const Color(0xFF01875F),
};

/// Logo 在徽标内的占比(横向字标适当放大)。
double _logoScale(MarketType m) => switch (m) {
  MarketType.huawei => 0.68,
  MarketType.xiaomi => 0.68,
  MarketType.oppo => 0.78,
  MarketType.vivo => 0.78,
  MarketType.honor => 0.84,
  MarketType.tencent => 0.68,
  MarketType.googlePlay => 0.68,
};

/// 圆角方形市场徽标(品牌色底 + 官方品牌 Logo)。
class MarketBadge extends StatelessWidget {
  const MarketBadge(this.market, {super.key, this.size = 28});

  final MarketType market;
  final double size;

  @override
  Widget build(BuildContext context) {
    final logoSize = size * _logoScale(market);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: marketColor(market),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: switch (market) {
        MarketType.googlePlay => Icon(Icons.play_arrow_rounded, size: logoSize, color: Colors.white),
        // 应用宝暂无统一官方 Logo 资产，暂用通用应用图标占位。
        MarketType.tencent => Icon(Icons.apps_rounded, size: logoSize, color: Colors.white),
        _ => SvgPicture.asset(
            'assets/markets/${market.storageKey}.svg',
            width: logoSize,
            height: logoSize,
            fit: BoxFit.contain,
          ),
      },
    );
  }
}

/// 胶囊状态标签(圆点 + 文案)。
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.text,
    required this.color,
    this.showDot = true,
  });

  final String text;
  final Color color;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// 删除配置前的确认弹窗。
Future<bool> confirmDeleteProfile(BuildContext context, String pkg) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('删除配置'),
      content: Text('确定删除包名「$pkg」的配置？其本机保存的 API 凭证也会被清除。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// 导入同名配置时的冲突确认:取消返回 false,覆盖返回 true。
Future<bool> confirmOverwriteProfile(BuildContext context, String pkg) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('配置已存在'),
      content: Text('包名「$pkg」已存在配置,导入将覆盖其全部市场凭证,是否继续?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('覆盖'),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// 区块标题:主标题 + 弱化说明。
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: 0.1,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.textTertiary),
            ),
          ),
        ],
      ],
    );
  }
}

/// 表单区块小标题:主标题 + 弱化说明。
class FieldHeading extends StatelessWidget {
  const FieldHeading({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
            ),
          ),
        ],
      ],
    );
  }
}

/// 文件拖入区:整块可点击,拖拽时高亮。
class FileDropZone extends StatelessWidget {
  const FileDropZone({
    super.key,
    required this.dragging,
    required this.onPick,
    required this.title,
    required this.dragTitle,
    required this.subtitle,
    this.enabled = true,
  });

  final bool dragging;
  final VoidCallback onPick;
  final String title;
  final String dragTitle;
  final String subtitle;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        hoverColor: AppColors.primarySoft.withValues(alpha: 0.55),
        onTap: enabled ? onPick : null,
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
          child: Opacity(
            opacity: enabled ? 1 : 0.55,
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
                  dragging ? dragTitle : title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 已选安装包信息卡:图标、文件名、元信息与解析告警。
class SelectedFileCard extends StatelessWidget {
  const SelectedFileCard({
    super.key,
    required this.apk,
    required this.profilePackage,
    required this.kind,
    required this.dragging,
    required this.onChange,
    required this.onClear,
    required this.dragHint,
    required this.parseFailedText,
    required this.mismatchAction,
    this.busy = false,
  });

  final ApkInfo apk;
  final String? profilePackage;

  /// 文件类型标识,如 APK / AAB,用于告警文案。
  final String kind;
  final bool dragging;
  final VoidCallback onChange;
  final VoidCallback onClear;
  final String dragHint;
  final String parseFailedText;

  /// 包名不一致时的后续动作,如“上传到当前配置的市场”。
  final String mismatchAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final mismatch = apk.packageName != null && profilePackage != null && apk.packageName != profilePackage;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dragging ? AppColors.primarySoft.withValues(alpha: 0.45) : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: dragging ? AppColors.primary : AppColors.border,
          width: dragging ? 1.6 : 1,
        ),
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
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: apk.iconBackgroundColor != null ? Color(apk.iconBackgroundColor!) : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: apk.iconBytes != null
                    ? Image.memory(
                        apk.iconBytes!,
                        width: 36,
                        height: 36,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.android,
                          size: 20,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(
                        Icons.android,
                        size: 20,
                        color: AppColors.primary,
                      ),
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
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : onChange,
                icon: const Icon(Icons.swap_horiz, size: 15),
                label: const Text('更换'),
              ),
              IconButton(
                tooltip: '移除',
                icon: const Icon(Icons.close, size: 16),
                onPressed: busy ? null : onClear,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _MetaBox(label: '包名', value: apk.packageName),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: _MetaBox(label: 'versionName', value: apk.versionName),
              ),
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
          if (dragging)
            _InfoBanner(
              color: AppColors.primary,
              icon: Icons.file_download_outlined,
              text: dragHint,
            ),
          if (apk.parseFailed)
            _InfoBanner(
              color: AppColors.danger,
              icon: Icons.error_outline,
              text: parseFailedText,
            ),
          if (mismatch)
            _InfoBanner(
              color: AppColors.warning,
              icon: Icons.warning_amber_rounded,
              text: '$kind 包名（${apk.packageName}）与当前配置（$profilePackage）不一致，仍会$mismatchAction。',
            ),
        ],
      ),
    );
  }
}

/// 提交模式切换:紧凑分段按钮。
class ModeSelector extends StatelessWidget {
  const ModeSelector({
    super.key,
    required this.uploadOnly,
    required this.submitLabel,
    required this.uploadOnlyLabel,
    required this.onChanged,
  });

  final bool uploadOnly;
  final String submitLabel;
  final String uploadOnlyLabel;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onChanged == null ? 0.55 : 1,
      child: SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(submitLabel)),
          ButtonSegment(value: true, label: Text(uploadOnlyLabel)),
        ],
        selected: {uploadOnly},
        showSelectedIcon: false,
        onSelectionChanged: onChanged == null ? null : (s) => onChanged!(s.first),
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.border),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return AppColors.surfaceMuted;
            }
            return states.contains(WidgetState.selected) ? AppColors.primarySoft : AppColors.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return AppColors.primary;
            }
            return AppColors.textSecondary;
          }),
        ),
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

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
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

/// 上传进度行:展示市场、状态与结果文案;点击结果可查看完整内容并一键复制。
class UploadTaskRow extends StatelessWidget {
  const UploadTaskRow({super.key, required this.task});

  final UploadTask task;

  @override
  Widget build(BuildContext context) {
    final failed = task.state == UploadState.failed;
    final running =
        task.state == UploadState.uploading || task.state == UploadState.submitting;
    final msg = task.message ?? task.state.label;
    final text = Text(
      msg,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        color: failed ? AppColors.danger : AppColors.textSecondary,
      ),
    );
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
          UploadStateIcon(state: task.state),
          const SizedBox(width: 6),
          Expanded(
            child: running
                ? Tooltip(message: msg, child: text)
                : Tooltip(
                    message: msg,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => _showResultDialog(context, msg),
                      child: Row(
                        children: [
                          Expanded(child: text),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.copy,
                            size: 13,
                            color: AppColors.textTertiary,
                          ),
                        ],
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

  Future<void> _showResultDialog(BuildContext context, String msg) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${task.market.displayName} 上传结果'),
        content: SizedBox(
          width: 560,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: SelectableText(
                msg,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: msg));
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('已复制'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('一键复制'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

class UploadStateIcon extends StatelessWidget {
  const UploadStateIcon({super.key, required this.state});

  final UploadState state;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      UploadState.success =>
        const Icon(Icons.check_circle, size: 16, color: AppColors.success),
      UploadState.failed =>
        const Icon(Icons.error, size: 16, color: AppColors.danger),
      UploadState.idle => const Icon(
          Icons.radio_button_unchecked,
          size: 16,
          color: AppColors.textTertiary,
        ),
      UploadState.uploaded =>
        const Icon(Icons.check_circle_outline, size: 16, color: AppColors.primary),
      UploadState.uploading || UploadState.submitting => const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
    };
  }
}
