import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/ui/market_credential_dialog.dart';
import 'package:apk_market_uploader/ui/theme.dart';

void main() {
  testWidgets('市场配置弹窗中点击问号图标弹出配置指引', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: TextButton(
                  onPressed: () => showMarketCredentialDialog(
                    context,
                    ref,
                    packageName: 'com.example.app',
                    market: MarketType.huawei,
                  ),
                  child: const Text('打开配置'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('华为应用市场 配置'), findsOneWidget);
    expect(find.byTooltip('配置指引'), findsOneWidget);
    await tester.tap(find.byTooltip('配置指引'));
    await tester.pumpAndSettle();

    expect(find.text('华为应用市场 配置指引'), findsOneWidget);
    expect(find.textContaining('开发者级凭证'), findsOneWidget);
    expect(find.text('打开官方文档'), findsOneWidget);
  });
}
