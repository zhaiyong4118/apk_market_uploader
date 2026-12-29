import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/apk_status.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import 'market_credential_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

/// 单市场状态卡片:版本/日期/审核状态 + 凭证补全引导 + 跳转后台/刷新。
class MarketStatusCard extends ConsumerWidget {
  const MarketStatusCard({
    super.key,
    required this.market,
    required this.status,
    required this.credential,
    required this.packageName,
    this.refreshing = false,
    this.onRefresh,
  });

  final MarketType market;
  final ApkStatus? status;
  final MarketCredential credential;
  final String packageName;
  final bool refreshing;
  final VoidCallback? onRefresh;

  bool get _notSupported => (status?.error ?? '').contains('未开放');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = credential.isConfigured;
    final incomplete = credential.isIncomplete;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MarketBadge(market, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    market.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _TopAction(
                  icon: Icons.tune,
                  label: '配置',
                  color: incomplete ? AppColors.warning : AppColors.textSecondary,
                  onTap: () => _edit(context, ref),
                ),
                const SizedBox(width: 2),
                _TopAction(
                  icon: Icons.open_in_new,
                  label: '后台',
                  onTap: _openConsole,
                ),
                const SizedBox(width: 2),
                if (market.info.supportsApi)
                  _RefreshButton(
                    refreshing: refreshing,
                    onPressed: onRefresh,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (market == MarketType.googlePlay)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Google Play 固定发布到正式版（production）轨道。轨道状态不代表审核结果，审核及实际可用情况以 Play Console 为准。',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ),
            _Body(
              market: market,
              status: status,
              configured: configured,
              incomplete: incomplete,
              missingLabels: credential.missingRequiredLabels,
              notSupported: _notSupported,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) => showMarketCredentialDialog(
    context,
    ref,
    packageName: packageName,
    market: market,
    initial: credential.fields,
  );

  Future<void> _openConsole() async {
    final url = market.info.consoleUrlBuilder(packageName);
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.market,
    required this.status,
    required this.configured,
    required this.incomplete,
    required this.missingLabels,
    required this.notSupported,
  });

  final MarketType market;
  final ApkStatus? status;
  final bool configured;
  final bool incomplete;
  final List<String> missingLabels;
  final bool notSupported;

  Widget get _pill {
    if (!configured) {
      return incomplete ? const StatusPill(text: '待完善', color: AppColors.warning) : const StatusPill(text: '未配置', color: AppColors.textTertiary);
    }
    final s = status;
    if (s == null) {
      return const StatusPill(text: '待刷新', color: AppColors.textTertiary);
    }
    if (!s.ok) {
      return notSupported ? const StatusPill(text: '不支持查询', color: AppColors.textTertiary) : const StatusPill(text: '查询失败', color: AppColors.danger);
    }
    if (s.rawStatus != null) {
      return StatusPill(text: s.rawStatus!, color: AppColors.textSecondary);
    }
    final st = s.status ?? ReviewStatus.unknown;
    final color = switch (st) {
      ReviewStatus.published || ReviewStatus.approved => AppColors.success,
      ReviewStatus.reviewing => AppColors.warning,
      ReviewStatus.rejected => AppColors.danger,
      _ => AppColors.textSecondary,
    };
    return StatusPill(text: st.label, color: color);
  }

  @override
  Widget build(BuildContext context) {
    if (!market.info.supportsApi) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatusPill(text: '仅支持后台', color: AppColors.textTertiary),
          const SizedBox(height: 8),
          _Hint('${market.shortName}暂未开放 API，点击「后台」前往官方后台手动上传。'),
        ],
      );
    }
    if (!configured && !incomplete) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pill,
          const SizedBox(height: 8),
          const _Hint('尚未配置该市场凭证'),
        ],
      );
    }
    if (incomplete) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pill,
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline, size: 13, color: AppColors.warning),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '缺少凭证：${missingLabels.join('、')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '补全后即可查询与上传',
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
        ],
      );
    }
    final s = status;
    if (s == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pill,
          const SizedBox(height: 8),
          const _Hint('点击刷新查询最新版本与审核状态'),
        ],
      );
    }
    if (!s.ok) {
      if (notSupported) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _pill,
            const SizedBox(height: 8),
            const _Hint('该市场未开放状态查询，请前往后台查看'),
          ],
        );
      }
      final err = s.error ?? '未知错误';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pill,
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _showError(context, err),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  err,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  '点击查看完整错误',
                  style: TextStyle(fontSize: 11, color: AppColors.primary),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    s.status == ReviewStatus.reviewing && market == MarketType.xiaomi
                        ? '线上版本'
                        : '当前版本',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      s.versionName ?? '-',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (s.versionCode != null)
                    Text(
                      ' (${s.versionCode})',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _pill,
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            const Icon(Icons.schedule, size: 12, color: AppColors.textTertiary),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                _formatTime(s.updatedAt) ?? '更新时间未知',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
        if (market == MarketType.xiaomi && s.status == ReviewStatus.reviewing) ...[
          const SizedBox(height: 5),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.info_outline, size: 12, color: AppColors.warning),
              ),
              SizedBox(width: 4),
              Expanded(
                child: Text(
                  '小米接口不返回审核中版本，此版本号为线上版本，审核版本请到后台手动核实',
                  style: TextStyle(fontSize: 11.5, height: 1.4, color: AppColors.warning),
                ),
              ),
            ],
          ),
        ],
        if ((s.updateDesc ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 5),
          _DetailLine(
            text: '更新说明：${s.updateDesc!.trim()}',
            title: '更新说明',
            content: s.updateDesc!.trim(),
            color: AppColors.textSecondary,
          ),
        ],
        if ((s.auditOpinion ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 5),
          _DetailLine(
            text: '审核意见：${s.auditOpinion!.trim()}',
            title: '审核意见',
            content: s.auditOpinion!.trim(),
            color: s.status == ReviewStatus.rejected ? AppColors.danger : AppColors.textSecondary,
          ),
        ],
      ],
    );
  }

  void _showError(BuildContext context, String err) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.error_outline, size: 20, color: AppColors.danger),
            const SizedBox(width: 8),
            Expanded(child: Text('${market.displayName} 查询失败')),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: SelectableText(
                err,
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
              await Clipboard.setData(ClipboardData(text: err));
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

/// 最多两行展示，点击弹窗展示可复制详情。
class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.text,
    required this.title,
    required this.content,
    required this.color,
  });

  final String text;
  final String title;
  final String content;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () => _showDetailDialog(context, title, content),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, height: 1.4, color: color),
      ),
    );
  }

  Future<void> _showDetailDialog(
    BuildContext context,
    String title,
    String content,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 520,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: SingleChildScrollView(
              child: SelectableText(
                content,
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
              await Clipboard.setData(ClipboardData(text: content));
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

/// 卡片右上角单市场刷新按钮。
class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.refreshing, this.onPressed});

  final bool refreshing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: '刷新该市场',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
      splashRadius: 15,
      iconSize: 15,
      onPressed: refreshing ? null : onPressed,
      icon: refreshing
          ? const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh, size: 15, color: AppColors.textSecondary),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 12,
        height: 1.45,
        color: AppColors.textTertiary,
      ),
    );
  }
}

/// 卡片右上角操作入口(修改配置/后台)。
class _TopAction extends StatelessWidget {
  const _TopAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = AppColors.textSecondary,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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

/// 统一各市场时间展示为 `yyyy-MM-dd HH:mm:ss`(无法识别时原样返回)。
///
/// 覆盖:华为 `2026-12-21 11:22:53`、OPPO `2026年12月21日 19:26:55`、
/// 荣耀 `2026-12-22T17:23:42+0800`。
String? _formatTime(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  final iso = RegExp(r'^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2}:\d{2})').firstMatch(s);
  if (iso != null) return '${iso.group(1)} ${iso.group(2)}';
  final cn = RegExp(r'^(\d{4})年(\d{1,2})月(\d{1,2})日\s*(\d{2}:\d{2}:\d{2})').firstMatch(s);
  if (cn != null) {
    final month = cn.group(2)!.padLeft(2, '0');
    final day = cn.group(3)!.padLeft(2, '0');
    return '${cn.group(1)}-$month-$day ${cn.group(4)}';
  }
  return s;
}
