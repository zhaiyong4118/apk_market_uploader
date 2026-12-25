import 'package:flutter/material.dart';

import '../models/market_type.dart';
import 'theme.dart';

/// 市场品牌色。
Color marketColor(MarketType m) => switch (m) {
      MarketType.huawei => const Color(0xFFD7282F),
      MarketType.xiaomi => const Color(0xFFFF6900),
      MarketType.oppo => const Color(0xFF009B4D),
      MarketType.vivo => const Color(0xFF415FFF),
      MarketType.honor => const Color(0xFF0F62FE),
    };

/// 市场单字缩写(用于徽标)。
String marketShort(MarketType m) => switch (m) {
      MarketType.huawei => '华',
      MarketType.xiaomi => '米',
      MarketType.oppo => 'O',
      MarketType.vivo => 'V',
      MarketType.honor => '荣',
    };

/// 圆角方形市场徽标。
class MarketBadge extends StatelessWidget {
  const MarketBadge(this.market, {super.key, this.size = 28});

  final MarketType market;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = marketColor(market);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        marketShort(market),
        style: TextStyle(
          fontSize: size * 0.46,
          fontWeight: FontWeight.w700,
          color: color,
          height: 1,
        ),
      ),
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
