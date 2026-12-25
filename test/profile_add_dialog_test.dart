import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/ui/profile_add_dialog.dart';
import 'package:apk_market_uploader/ui/theme.dart';

void main() {
  testWidgets('新增配置弹窗只含包名与应用名,并校验空包名', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: TextButton(
                  onPressed: () => showAddProfileDialog(context, ref),
                  child: const Text('新增'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('新增'));
    await tester.pumpAndSettle();

    expect(find.text('新增应用配置'), findsOneWidget);
    expect(find.textContaining('包名'), findsWidgets);
    expect(find.textContaining('应用名'), findsWidgets);
    expect(find.byType(TextFormField), findsNWidgets(2));

    await tester.tap(find.text('保存'));
    await tester.pump();

    expect(find.text('包名不能为空'), findsOneWidget);
  });
}
