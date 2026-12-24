import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/apk_status.dart';
import '../models/market_type.dart';
import '../providers/app_controller.dart';

/// 单市场状态卡片(b):版本/日期/审核状态 + 跳转后台/刷新。
class MarketStatusCard extends ConsumerWidget {
  const MarketStatusCard({
    super.key,
    required this.market,
    required this.status,
    required this.configured,
  });

  final MarketType market;
  final ApkStatus? status;
  final bool configured;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 260,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(market.displayName,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  _StatusChip(configured: configured, status: status),
                ],
              ),
              const SizedBox(height: 8),
              _Body(
                market: market,
                status: status,
                configured: configured,
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: _openConsole,
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('后台'),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '刷新',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: configured
                        ? () => ref
                            .read(appControllerProvider.notifier)
                            .refreshStatuses()
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openConsole() async {
    final url = market.info.consoleUrlBuilder(null);
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.configured, required this.status});
  final bool configured;
  final ApkStatus? status;

  @override
  Widget build(BuildContext context) {
    if (!configured) {
      return const _Tag(text: '未配置', color: Colors.blueGrey);
    }
    final s = status;
    if (s == null) return const _Tag(text: '待刷新', color: Colors.grey);
    if (!s.ok) {
      final notSupported = (s.error ?? '').contains('未开放');
      return _Tag(
        text: notSupported ? '不支持查询' : '查询失败',
        color: notSupported ? Colors.blueGrey : Colors.redAccent,
      );
    }
    final st = s.status ?? ReviewStatus.unknown;
    final color = switch (st) {
      ReviewStatus.published || ReviewStatus.approved => Colors.green,
      ReviewStatus.reviewing => Colors.orange,
      ReviewStatus.rejected => Colors.redAccent,
      _ => Colors.grey,
    };
    return _Tag(text: st.label, color: color);
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.market,
    required this.status,
    required this.configured,
  });
  final MarketType market;
  final ApkStatus? status;
  final bool configured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    if (!configured) {
      return Text('未启用或未填凭证', style: small);
    }
    final s = status;
    if (s == null) return Text('点击刷新获取市场状态', style: small);
    if (!s.ok) {
      final err = s.error ?? '—';
      return InkWell(
        onTap: () => _showDetail(context, err),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(err,
                style: small?.copyWith(color: theme.colorScheme.error),
                maxLines: 3,
                overflow: TextOverflow.ellipsis),
            Text('点击查看完整错误',
                style: small?.copyWith(
                    color: theme.colorScheme.primary, fontSize: 11)),
          ],
        ),
      );
    }
    final lines = <Widget>[
      if (s.versionName != null || s.versionCode != null)
        _row(theme, '版本',
            '${s.versionName ?? '-'} (${s.versionCode ?? '-'})'),
      if (s.updatedAt != null) _row(theme, '更新', s.updatedAt!),
    ];
    if (lines.isEmpty) return Text('已获取状态', style: small);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines);
  }

  void _showDetail(BuildContext context, String err) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${market.displayName} 查询失败'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(err),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                  text: '$k  ',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: Colors.grey)),
              TextSpan(text: v, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 12, color: color)),
    );
  }
}
