import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/market_type.dart';
import 'theme.dart';
import 'widgets.dart';

/// 展示某市场的凭证配置指引弹窗(步骤 + 官方文档链接)。
Future<void> showMarketGuideDialog(BuildContext context, MarketType market) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          MarketBadge(market, size: 26),
          const SizedBox(width: 10),
          Expanded(child: Text('${market.displayName} 配置指引')),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < market.info.guideSteps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        margin: const EdgeInsets.only(top: 1),
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: AppColors.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                            height: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          market.info.guideSteps[i],
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (market.info.guideUrl.isNotEmpty) ...[
                const SizedBox(height: 4),
                SelectableText(
                  market.info.guideUrl,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (market.info.guideUrl.isNotEmpty)
          TextButton.icon(
            onPressed: () => _openUrl(market.info.guideUrl),
            icon: const Icon(Icons.open_in_new, size: 15),
            label: const Text('打开官方文档'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

Future<void> _openUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
