import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apk_market_uploader/app_state.dart';
import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/providers/app_controller.dart';
import 'package:apk_market_uploader/services/apk_inspector.dart';
import 'package:apk_market_uploader/services/upload_orchestrator.dart';
import 'package:apk_market_uploader/storage/profile_repository.dart';
import 'package:apk_market_uploader/storage/secret_store.dart';
import 'package:apk_market_uploader/ui/theme.dart';
import 'package:apk_market_uploader/ui/google_play_panel.dart';
import 'package:apk_market_uploader/ui/upload_panel.dart';

class _Repo extends ProfileRepository {
  _Repo() : super(SecretStore());
  @override
  Future<List<AppProfile>> loadAll() async => [];
  @override
  Future<void> saveAll(List<AppProfile> profiles) async {}
}

class _App extends AppController {
  _App(SharedPreferences prefs)
    : super(
        repo: _Repo(),
        inspector: ApkInspector(),
        orchestrator: UploadOrchestrator(ApkInspector()),
        prefs: prefs,
      );

  @override
  Future<void> load() async {}
  @override
  Future<void> refreshStatuses({bool force = false}) async {}

  void seed(List<AppProfile> profiles) {
    state = AppState(profiles: profiles, selectedPackageName: profiles.first.packageName);
  }
}

void main() {
  testWidgets('发布市场复选项应用宝不可选中，其他已配置市场可正常勾选', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final app = _App(prefs)
      ..seed([
        AppProfile(
          packageName: 'com.example.app',
          markets: {
            MarketType.honor: const MarketCredential(
              type: MarketType.honor,
              fields: {'clientId': 'a', 'clientSecret': 'b'},
            ),
          },
        ),
      ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: SingleChildScrollView(child: UploadPanel())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('应用宝'), findsOneWidget);
    final tip = tester.widget<Tooltip>(
      find.ancestor(of: find.text('应用宝'), matching: find.byType(Tooltip)),
    );
    expect(tip.message, contains('暂未开放 API'));

    await tester.tap(find.text('应用宝'));
    await tester.pump();
    expect(app.state.selectedMarkets, isEmpty);

    await tester.tap(find.text('荣耀'));
    await tester.pump();
    expect(app.state.selectedMarkets, {MarketType.honor});
  });

  testWidgets('更新说明按包持久化并在切换时回显', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final profiles = [
      AppProfile(packageName: 'com.example.a', markets: const {}),
      AppProfile(packageName: 'com.example.b', markets: const {}),
    ];
    final app = _App(prefs)..seed(profiles);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: SingleChildScrollView(child: UploadPanel())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '修复已知问题');
    await tester.pump();
    expect(prefs.getString('update_desc_com.example.a'), '修复已知问题');

    app.selectProfile('com.example.b');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    await tester.enterText(find.byType(TextField).first, 'B 版本说明');
    await tester.pump();

    app.selectProfile('com.example.a');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '修复已知问题');
    expect(app.state.updateDesc, '修复已知问题');
  });

  testWidgets('Google Play 更新说明按包持久化并回显', (tester) async {
    SharedPreferences.setMockInitialValues({'google_play_notes_com.example.a': '上次填写的说明'});
    final prefs = await SharedPreferences.getInstance();
    final app = _App(prefs)
      ..seed([AppProfile(packageName: 'com.example.a', markets: const {})]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: SingleChildScrollView(child: GooglePlayPanel())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final notes = find.byKey(const ValueKey('google_play_notes'));
    expect(tester.widget<TextField>(notes).controller!.text, '上次填写的说明');
    await tester.enterText(notes, '新的版本说明');
    await tester.pump();
    expect(prefs.getString('google_play_notes_com.example.a'), '新的版本说明');
  });
}
