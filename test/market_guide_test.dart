import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/ui/profile_editor.dart';
import 'package:apk_market_uploader/ui/theme.dart';

void main() {
  testWidgets('编辑配置中点击市场问号图标弹出配置指引', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: TextButton(
                  onPressed: () => showProfileEditor(context, ref),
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

    expect(find.byTooltip('配置指引'), findsWidgets);
    await tester.tap(find.byTooltip('配置指引').first);
    await tester.pumpAndSettle();

    expect(find.text('华为应用市场 配置指引'), findsOneWidget);
    expect(find.textContaining('Connect API'), findsOneWidget);
    expect(find.text('打开官方文档'), findsOneWidget);
  });
}
