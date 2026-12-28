import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apk_market_uploader/app_state.dart';
import 'package:apk_market_uploader/models/apk_info.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/providers/app_controller.dart';
import 'package:apk_market_uploader/services/apk_inspector.dart';
import 'package:apk_market_uploader/services/upload_orchestrator.dart';
import 'package:apk_market_uploader/storage/profile_repository.dart';
import 'package:apk_market_uploader/storage/secret_store.dart';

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
}

const _pkg = 'com.example.a';

ApkInfo _apk(String name, int code) => ApkInfo(
  filePath: '/tmp/app.apk',
  fileName: 'app.apk',
  size: 1,
  packageName: _pkg,
  versionName: name,
  versionCode: code,
);

ApkStatus _online(ReviewStatus status, String name, int code) => ApkStatus(
  market: MarketType.xiaomi,
  ok: true,
  status: status,
  versionName: name,
  versionCode: code,
);

void main() {
  test('小米审核中无本地记录时用选中 APK 版本兜底并写入记录', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final app = _App(prefs)
      ..state = AppState(
        profiles: [AppProfile(packageName: _pkg, markets: const {})],
        selectedPackageName: _pkg,
        apk: _apk('V1.1.34', 1134),
      );

    final result = app.applyXiaomiPending(
      _pkg,
      _online(ReviewStatus.reviewing, 'V1.1.33', 1133),
    );
    expect(result.status, ReviewStatus.reviewing);
    expect(result.versionName, 'V1.1.34');
    expect(result.versionCode, 1134);
    expect(prefs.getString('xiaomi_pending_$_pkg'), isNotNull);
  });

  test('小米审核中优先展示本地待审版本', () async {
    final stored = jsonEncode({'versionName': 'V1.1.34', 'versionCode': 1134});
    SharedPreferences.setMockInitialValues({'xiaomi_pending_$_pkg': stored});
    final prefs = await SharedPreferences.getInstance();
    final app = _App(prefs)
      ..state = AppState(
        profiles: [AppProfile(packageName: _pkg, markets: const {})],
        selectedPackageName: _pkg,
        apk: _apk('V1.1.35', 1135),
      );

    final result = app.applyXiaomiPending(
      _pkg,
      _online(ReviewStatus.reviewing, 'V1.1.33', 1133),
    );
    expect(result.versionName, 'V1.1.34');
    expect(result.versionCode, 1134);
  });

  test('小米线上版本追平待审版本后清除本地记录', () async {
    final stored = jsonEncode({'versionName': 'V1.1.34', 'versionCode': 1134});
    SharedPreferences.setMockInitialValues({'xiaomi_pending_$_pkg': stored});
    final prefs = await SharedPreferences.getInstance();
    final app = _App(prefs)
      ..state = AppState(
        profiles: [AppProfile(packageName: _pkg, markets: const {})],
        selectedPackageName: _pkg,
      );

    final result = app.applyXiaomiPending(
      _pkg,
      _online(ReviewStatus.published, 'V1.1.34', 1134),
    );
    expect(result.status, ReviewStatus.published);
    expect(result.versionCode, 1134);
    expect(prefs.getString('xiaomi_pending_$_pkg'), isNull);
  });
}
