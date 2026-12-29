import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/ui/market_status_card.dart';
import 'package:apk_market_uploader/ui/theme.dart';
import 'package:apk_market_uploader/ui/widgets.dart';

void main() {
  testWidgets('启用但缺 clientSecret 时卡片精确提示缺哪一项', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 176,
              child: MarketStatusCard(
                market: MarketType.honor,
                status: null,
                credential: const MarketCredential(
                  type: MarketType.honor,
                  fields: {'clientId': 'cid'},
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('待完善'), findsOneWidget);
    expect(find.textContaining('缺少凭证：Client Secret'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
  });

  testWidgets('完全未填写凭证的市场展示未配置状态', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 176,
              child: MarketStatusCard(
                market: MarketType.huawei,
                status: null,
                credential: const MarketCredential(type: MarketType.huawei),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('尚未配置该市场凭证'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
  });

  testWidgets('更新说明与审核意见最多两行,点击弹窗可查看与复制', (tester) async {
    const longDesc = '1.新增离线缓存功能 2.修复部分机型崩溃闪退问题 3.优化首页加载速度并精简冗余资源';
    const longOpinion = '应用截图与当前版本不符，请重新上传包含新功能页面的截图后再次提交审核';
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: MarketStatusCard(
                market: MarketType.vivo,
                status: const ApkStatus(
                  market: MarketType.vivo,
                  ok: true,
                  versionName: '2.0.0',
                  status: ReviewStatus.rejected,
                  auditOpinion: longOpinion,
                  updateDesc: longDesc,
                ),
                credential: const MarketCredential(
                  type: MarketType.vivo,
                  fields: {'accessKey': 'a', 'accessSecret': 'b'},
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    final descText = tester.widget<Text>(find.textContaining('更新说明：'));
    expect(descText.maxLines, 2);
    expect(descText.overflow, TextOverflow.ellipsis);
    final opinionText = tester.widget<Text>(find.textContaining('审核意见：'));
    expect(opinionText.maxLines, 2);
    expect(opinionText.overflow, TextOverflow.ellipsis);
    expect(find.byTooltip('刷新该市场'), findsOneWidget);

    await tester.tap(find.textContaining('审核意见：'));
    await tester.pumpAndSettle();
    expect(find.text('审核意见'), findsOneWidget);
    expect(find.text(longOpinion), findsOneWidget);
    expect(find.text('一键复制'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text(longOpinion), findsNothing);
  });

  testWidgets('查询失败弹窗展示完整错误并支持一键复制', (tester) async {
    const longErr =
        'FormatInvalid character (at character 953) ...5gnAwaYoVMkKqs06u5dP/MMoedva3PCu9tBkNSQpAnle2BiYg==-----ENDCERTIFICATE-----';
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: MarketStatusCard(
                market: MarketType.xiaomi,
                status: const ApkStatus(
                  market: MarketType.xiaomi,
                  ok: false,
                  error: longErr,
                ),
                credential: const MarketCredential(
                  type: MarketType.xiaomi,
                  fields: {'userName': 'u', 'publicKey': 'p', 'privateKey': 's'},
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('点击查看完整错误'), findsOneWidget);
    await tester.tap(find.textContaining('点击查看完整错误'));
    await tester.pumpAndSettle();
    expect(find.text('小米应用商店 查询失败'), findsOneWidget);
    expect(find.text(longErr), findsWidgets);
    expect(find.text('一键复制'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
  });

  testWidgets('第一行展示版本与状态，第二行展示时间', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 380,
              child: MarketStatusCard(
                market: MarketType.huawei,
                status: const ApkStatus(
                  market: MarketType.huawei,
                  ok: true,
                  versionName: '1.2.3',
                  versionCode: 12,
                  updatedAt: '2026-12-20 10:00:00',
                  status: ReviewStatus.published,
                ),
                credential: const MarketCredential(
                  type: MarketType.huawei,
                  fields: {
                    'clientId': 'c',
                    'clientSecret': 's',
                    'appId': 'a',
                  },
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    final versionY = tester.getCenter(find.text('1.2.3')).dy;
    final timeY = tester.getCenter(find.text('2026-12-20 10:00:00')).dy;
    final pillY = tester.getCenter(find.text('已上架')).dy;
    expect((versionY - pillY).abs(), lessThan(6));
    expect(timeY, greaterThan(versionY + 10));
    // 状态 pill 贴内容区右边缘(卡片宽 380 - 左右 padding 14)。
    final pillRight = tester.getTopRight(find.byType(StatusPill)).dx;
    expect(pillRight, closeTo(380 - 14, 1));
    expect(find.text('配置'), findsOneWidget);
    expect(find.text('后台'), findsOneWidget);
  });

  testWidgets('无 API 市场卡片展示后台说明并隐藏刷新按钮', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 176,
              child: MarketStatusCard(
                market: MarketType.tencent,
                status: null,
                credential: const MarketCredential(type: MarketType.tencent),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('腾讯应用宝'), findsOneWidget);
    expect(find.text('仅支持后台'), findsOneWidget);
    expect(find.textContaining('暂未开放 API'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
    expect(find.text('后台'), findsOneWidget);
    expect(find.byTooltip('刷新该市场'), findsNothing);
  });

  testWidgets('小米审核中时标记版本号为线上版本并提示手动核实', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: MarketStatusCard(
                market: MarketType.xiaomi,
                status: const ApkStatus(
                  market: MarketType.xiaomi,
                  ok: true,
                  versionName: 'V1.1.33',
                  versionCode: 1133,
                  status: ReviewStatus.reviewing,
                ),
                credential: const MarketCredential(
                  type: MarketType.xiaomi,
                  fields: {'userName': 'u', 'publicKey': 'p', 'privateKey': 's'},
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('线上版本'), findsOneWidget);
    expect(find.text('当前版本'), findsNothing);
    expect(find.textContaining('审核版本请到后台手动核实'), findsOneWidget);
  });

  testWidgets('其他市场审核中不显示小米核实提示', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: MarketStatusCard(
                market: MarketType.huawei,
                status: const ApkStatus(
                  market: MarketType.huawei,
                  ok: true,
                  versionName: 'V1.1.34',
                  versionCode: 1134,
                  status: ReviewStatus.reviewing,
                ),
                credential: const MarketCredential(
                  type: MarketType.huawei,
                  fields: {'clientId': 'c', 'clientSecret': 's', 'appId': 'a'},
                ),
                packageName: 'com.bjtxts.skyward',
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('当前版本'), findsOneWidget);
    expect(find.textContaining('手动核实'), findsNothing);
  });

  testWidgets('各市场时间展示统一为 yyyy-MM-dd HH:mm:ss', (tester) async {
    Future<void> pump(String time) => tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: buildAppTheme(),
              home: Scaffold(
                body: SizedBox(
                  width: 380,
                  child: MarketStatusCard(
                    market: MarketType.oppo,
                    status: ApkStatus(
                      market: MarketType.oppo,
                      ok: true,
                      versionName: '1.0.0',
                      updatedAt: time,
                      status: ReviewStatus.published,
                    ),
                    credential: const MarketCredential(
                      type: MarketType.oppo,
                      fields: {'clientId': 'c', 'clientSecret': 's'},
                    ),
                    packageName: 'com.example.app',
                  ),
                ),
              ),
            ),
          ),
        );

    await pump('2026年12月21日 19:26:55');
    expect(find.text('2026-12-21 19:26:55'), findsOneWidget);

    await pump('2026-12-22T17:23:42+0800');
    expect(find.text('2026-12-22 17:23:42'), findsOneWidget);
  });
}
