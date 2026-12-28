import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/ui/market_credential_dialog.dart';
import 'package:apk_market_uploader/ui/theme.dart';

Widget _host(MarketType market) {
  return ProviderScope(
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
                market: market,
              ),
              child: const Text('打开配置'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('配置弹窗内直接展示步骤与避坑提示,不再有问号入口', (tester) async {
    await tester.pumpWidget(_host(MarketType.huawei));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('华为应用市场 配置'), findsOneWidget);
    expect(find.byTooltip('配置指引'), findsNothing);
    expect(find.byIcon(Icons.help_outline), findsNothing);

    expect(find.text('配置指引'), findsOneWidget);
    expect(find.textContaining('开发者级凭证'), findsWidgets);
    expect(find.text('避坑提示'), findsOneWidget);
    expect(find.textContaining('项目级凭证'), findsOneWidget);
    expect(find.text('官方文档'), findsOneWidget);
  });

  testWidgets('OPPO 配置弹窗包含服务端应用与19位 Client ID 提示', (tester) async {
    await tester.pumpWidget(_host(MarketType.oppo));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.textContaining('服务端应用'), findsWidgets);
    expect(find.textContaining('Client Id应该包含19个字符'), findsOneWidget);
  });

  testWidgets('小米公钥格式错误时保存前校验提示', (tester) async {
    await tester.pumpWidget(_host(MarketType.xiaomi));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.textContaining('拖入公钥'), findsWidgets);
    await tester.enterText(find.byType(TextFormField).at(0), 'dev@example.com');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'MIIBIjANBgkq-----ENDCERTIFICATE-----',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'pwd');
    await tester.tap(find.text('保存'));
    await tester.pump();

    expect(find.textContaining('公钥格式无法识别'), findsOneWidget);
  });

  testWidgets('Google Play 配置弹窗包含服务账号指引与导入后邮箱提示', (tester) async {
    await tester.pumpWidget(_host(MarketType.googlePlay));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('导入服务账号 JSON'), findsOneWidget);
    expect(find.textContaining('Google Play Android Developer API'), findsWidgets);
    expect(find.textContaining('用户和权限'), findsWidgets);
    expect(find.textContaining('权限不足'), findsWidgets);

    final pem = File('test/fixtures/priv.pem').readAsStringSync();
    final json = jsonEncode({
      'type': 'service_account',
      'client_email': 'play-publisher@example.iam.gserviceaccount.com',
      'private_key': pem,
    });
    await tester.enterText(find.byType(TextFormField), json);
    await tester.pump();
    expect(find.textContaining('服务账号邮箱：play-publisher@example.iam.gserviceaccount.com'), findsOneWidget);
  });

  testWidgets('小米账号填写手机号时保存前校验提示邮箱', (tester) async {
    await tester.pumpWidget(_host(MarketType.xiaomi));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), '13800138000');
    await tester.enterText(find.byType(TextFormField).at(1), 'pubkey');
    await tester.enterText(find.byType(TextFormField).at(2), 'pwd');
    await tester.tap(find.text('保存'));
    await tester.pump();

    expect(find.textContaining('请填写邮箱'), findsOneWidget);
  });

  testWidgets('应用宝配置弹窗不给配置项，仅展示说明与后台入口', (tester) async {
    await tester.pumpWidget(_host(MarketType.tencent));

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('腾讯应用宝'), findsOneWidget);
    expect(find.text('暂未开放 API · 仅支持后台手动发布'), findsOneWidget);
    expect(find.textContaining('暂未开放上传与状态查询 API'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('保存'), findsNothing);
    expect(find.text('取消'), findsNothing);
    expect(find.text('打开后台'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
  });
}
