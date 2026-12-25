import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/storage/profile_transfer.dart';
import 'package:apk_market_uploader/ui/theme.dart';
import 'package:apk_market_uploader/ui/widgets.dart';

AppProfile _sample() => AppProfile(
      packageName: 'com.example.app',
      displayName: '示例应用',
      markets: {
        MarketType.huawei: const MarketCredential(
          type: MarketType.huawei,
          fields: {'clientId': 'cid', 'clientSecret': 'sec', 'appId': 'app'},
        ),
        MarketType.xiaomi: const MarketCredential(
          type: MarketType.xiaomi,
          fields: {
            'userName': 'dev@example.com',
            'publicKey': '-----BEGIN PUBLIC KEY-----\nabc\n-----END PUBLIC KEY-----',
            'privateKey': 'pwd',
          },
        ),
      },
    );

void main() {
  test('导出再导入完整还原凭证（含敏感字段）', () {
    final text = ProfileTransfer.encode(_sample());
    final decoded = jsonDecode(text) as Map;
    expect(decoded['version'], ProfileTransfer.formatVersion);
    expect(
      decoded['profile']['markets']['huawei']['fields']['clientSecret'],
      'sec',
      reason: '导出文件需包含敏感字段以支持跨机器迁移',
    );

    final p = ProfileTransfer.decode(text);
    expect(p.packageName, 'com.example.app');
    expect(p.displayName, '示例应用');
    expect(p.credential(MarketType.huawei).fields['clientSecret'], 'sec');
    expect(p.credential(MarketType.huawei).isConfigured, isTrue);
    expect(p.credential(MarketType.xiaomi).fields['userName'], 'dev@example.com');
    expect(
      p.credential(MarketType.xiaomi).fields['publicKey'],
      contains('BEGIN PUBLIC KEY'),
    );
  });

  test('忽略未知市场与未知字段', () {
    final text = jsonEncode({
      'version': 1,
      'profile': {
        'packageName': 'com.example.app',
        'markets': {
          'unknown_market': {
            'fields': {'a': 'b'},
          },
          'honor': {
            'fields': {'clientId': 'cid', 'clientSecret': 'sec', 'bogus': 'x'},
          },
        },
      },
    });
    final p = ProfileTransfer.decode(text);
    expect(p.markets.keys, [MarketType.honor]);
    expect(
      p.credential(MarketType.honor).fields,
      {'clientId': 'cid', 'clientSecret': 'sec'},
    );
  });

  test('非法 JSON / 缺失包名抛 FormatException', () {
    expect(() => ProfileTransfer.decode('not json'), throwsFormatException);
    expect(() => ProfileTransfer.decode('[]'), throwsFormatException);
    expect(() => ProfileTransfer.decode('{"version":1}'), throwsFormatException);
    expect(
      () => ProfileTransfer.decode('{"profile":{"packageName":""}}'),
      throwsFormatException,
    );
  });

  testWidgets('导入冲突弹窗：取消返回 false，覆盖返回 true', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(builder: (context) {
            ctx = context;
            return const SizedBox();
          }),
        ),
      ),
    );

    final cancelFuture = confirmOverwriteProfile(ctx, 'com.example.app');
    await tester.pumpAndSettle();
    expect(find.text('配置已存在'), findsOneWidget);
    expect(find.textContaining('com.example.app'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await cancelFuture, isFalse);

    final overwriteFuture = confirmOverwriteProfile(ctx, 'com.example.app');
    await tester.pumpAndSettle();
    await tester.tap(find.text('覆盖'));
    await tester.pumpAndSettle();
    expect(await overwriteFuture, isTrue);
  });
}
