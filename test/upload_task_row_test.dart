import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/models/upload_task.dart';
import 'package:apk_market_uploader/ui/theme.dart';
import 'package:apk_market_uploader/ui/widgets.dart';

void main() {
  testWidgets('上传结果点击后在弹窗展示完整内容并支持一键复制', (tester) async {
    const longMsg =
        '小米推送失败(-3): 提交失败，版本号已存在，请提升 versionCode 后重试，详情参考开发者后台提示信息。';
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: SizedBox(
            width: 480,
            child: UploadTaskRow(
              task: UploadTask(
                market: MarketType.xiaomi,
                state: UploadState.failed,
                message: longMsg,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text(longMsg));
    await tester.pumpAndSettle();

    expect(find.text('小米应用商店 上传结果'), findsOneWidget);
    expect(find.text(longMsg), findsWidgets);
    expect(find.text('一键复制'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.text('一键复制'));
    await tester.pumpAndSettle();
    expect(copied, longMsg);
    expect(find.text('已复制'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('小米应用商店 上传结果'), findsNothing);
  });
}
