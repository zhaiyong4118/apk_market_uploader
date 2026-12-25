import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/ui/market_status_card.dart';
import 'package:apk_market_uploader/ui/theme.dart';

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
    expect(find.text('去补全'), findsOneWidget);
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
    expect(find.text('去配置'), findsOneWidget);
  });
}
