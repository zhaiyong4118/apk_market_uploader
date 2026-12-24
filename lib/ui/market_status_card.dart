import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/apk_status.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';
import 'profile_editor.dart';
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
  });

  final MarketType market;
  final ApkStatus? status;
  final MarketCredential credential;
  final String packageName;

  bool get _notSupported => (status?.error ?? '').contains('未开放');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = credential.isConfigured;
    final incomplete = credential.isIncomplete;
    final enabled = credential.enabled;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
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
                _pill(enabled: enabled, configured: configured),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _Body(
                market: market,
                status: status,
                enabled: enabled,
                configured: configured,
                incomplete: incomplete,
                missingLabels: credential.missingRequiredLabels,
                notSupported: _notSupported,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (incomplete)
                  _FooterAction(
                    icon: Icons.edit_outlined,
                    label: '去补全',
                    color: AppColors.warning,
                    onTap: () => _edit(context, ref),
                  )
                else if (!enabled)
                  _FooterAction(
                    icon: Icons.add,
                    label: '去启用',
                    color: AppColors.textSecondary,
                    onTap: () => _edit(context, ref),
                  )
                else
                  _FooterAction(
                    icon: Icons.refresh,
                    label: '刷新',
                    onTap: () =>
                        ref.read(appControllerProvider.notifier).refreshStatuses(),
                  ),
                const Spacer(),
                _FooterAction(
                  icon: Icons.open_in_new,
                  label: '后台',
                  onTap: _openConsole,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) => showProfileEditor(
        context,
        ref,
        existingPackageName: packageName,
      );

  Future<void> _openConsole() async {
    final url = market.info.consoleUrlBuilder(packageName);
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _pill({required bool enabled, required bool configured}) {
    if (!enabled) {
      return const StatusPill(
          text: '未启用', color: AppColors.textTertiary, showDot: true);
    }
    if (!configured) {
      return const StatusPill(text: '待完善', color: AppColors.warning);
    }
    final s = status;
    if (s == null) {
      return const StatusPill(text: '待刷新', color: AppColors.textTertiary);
    }
    if (!s.ok) {
      return _notSupported
          ? const StatusPill(text: '不支持查询', color: AppColors.textTertiary)
          : const StatusPill(text: '查询失败', color: AppColors.danger);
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
}

class _Body extends StatelessWidget {
  const _Body({
    required this.market,
    required this.status,
    required this.enabled,
    required this.configured,
    required this.incomplete,
    required this.missingLabels,
    required this.notSupported,
  });

  final MarketType market;
  final ApkStatus? status;
  final bool enabled;
  final bool configured;
  final bool incomplete;
  final List<String> missingLabels;
  final bool notSupported;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return const _Hint('未在配置中启用该市场');
    }
    if (incomplete) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                  child: Icon(Icons.error_outline,
                      size: 13, color: AppColors.warning),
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
      return const _Hint('点击刷新查询最新版本与审核状态');
    }
    if (!s.ok) {
      if (notSupported) {
        return const _Hint('该市场未开放状态查询，请前往后台查看');
      }
      final err = s.error ?? '未知错误';
      return InkWell(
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
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            const Text('当前版本',
                style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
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
                style: const TextStyle(
                    fontSize: 11.5, color: AppColors.textTertiary),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            const Icon(Icons.schedule, size: 12, color: AppColors.textTertiary),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                s.updatedAt ?? '更新时间未知',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
        if ((s.auditOpinion ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            '审核意见：${s.auditOpinion}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: AppColors.danger),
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
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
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

class _FooterAction extends StatelessWidget {
  const _FooterAction({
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
