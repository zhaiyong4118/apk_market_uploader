import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apk_market_uploader/app_state.dart';
import 'package:apk_market_uploader/markets/google_play_publisher.dart';
import 'package:apk_market_uploader/models/apk_info.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/providers/app_controller.dart';
import 'package:apk_market_uploader/providers/google_play_controller.dart';
import 'package:apk_market_uploader/services/apk_inspector.dart';
import 'package:apk_market_uploader/services/app_logger.dart';
import 'package:apk_market_uploader/services/upload_orchestrator.dart';
import 'package:apk_market_uploader/storage/profile_repository.dart';
import 'package:apk_market_uploader/storage/profile_transfer.dart';
import 'package:apk_market_uploader/storage/secret_store.dart';
import 'package:apk_market_uploader/ui/google_play_panel.dart';
import 'package:apk_market_uploader/ui/home_page.dart';
import 'package:apk_market_uploader/ui/upload_panel.dart';
import 'package:apk_market_uploader/ui/market_status_card.dart';

// Deliberately unusable credentials: only the mocked publisher sees this JSON.
const _json =
    '{"type":"service_account","client_email":"fake@example.invalid",'
    '"private_key":"TEST ONLY - NOT A KEY"}';

AppProfile _profile(String package) => AppProfile(
  packageName: package,
  markets: {
    MarketType.googlePlay: const MarketCredential(
      type: MarketType.googlePlay,
      fields: {'serviceAccountJson': _json},
    ),
    MarketType.honor: const MarketCredential(
      type: MarketType.honor,
      fields: {'clientId': 'fake', 'clientSecret': 'fake'},
    ),
  },
);

class _Query {
  _Query(this.package, this.json, this.options);
  final String package;
  final String json;
  final GooglePlayReleaseOptions options;
  final result = Completer<GooglePlayTrackStatus>();
}

class _Publish {
  _Publish(this.package, this.json, this.path, this.options, this.notes, this.uploadOnly);
  final String package;
  final String json;
  final String path;
  final GooglePlayReleaseOptions options;
  final String? notes;
  final bool uploadOnly;
  final result = Completer<GooglePlayPublishResult>();
}

class _Publisher extends GooglePlayPublisher {
  final queries = <_Query>[];
  final publishes = <_Publish>[];
  bool holdQueries = false;
  Object? queryError;
  List<GooglePlayRelease> releases = const [];

  @override
  Future<GooglePlayTrackStatus> queryTrack({
    required String packageName,
    required String serviceAccountJson,
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
  }) async {
    final call = _Query(packageName, serviceAccountJson, options);
    queries.add(call);
    if (holdQueries) return call.result.future;
    if (queryError != null) throw queryError!;
    return GooglePlayTrackStatus(track: options.track, releases: releases);
  }

  @override
  Future<GooglePlayPublishResult> publish({
    required String packageName,
    required String serviceAccountJson,
    required String aabPath,
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
    String? releaseNotes,
    bool uploadOnly = false,
  }) {
    final call = _Publish(packageName, serviceAccountJson, aabPath, options, releaseNotes, uploadOnly);
    publishes.add(call);
    return call.result.future;
  }
}

class _Repo extends ProfileRepository {
  _Repo() : super(SecretStore());
  int writes = 0;
  @override
  Future<List<AppProfile>> loadAll() async => [];
  @override
  Future<void> saveAll(List<AppProfile> profiles) async {
    writes++;
  }

  @override
  Future<void> upsertProfile(AppProfile profile) async {
    writes++;
  }

  @override
  Future<void> removeProfile(AppProfile profile) async {
    writes++;
  }
}

class _Inspector extends ApkInspector {
  @override
  Future<ApkInfo> inspect(String path) async => ApkInfo(filePath: path, fileName: 'local.apk', size: 12);
}

// Keep real AppController mutation/locking/default-selection behavior, but
// suppress startup and domestic status queries (no clients or network).
class _App extends AppController {
  _App(_Repo repo, SharedPreferences prefs)
    : super(
        repo: repo,
        inspector: _Inspector(),
        orchestrator: UploadOrchestrator(_Inspector()),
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

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // AppLogger is a singleton: keep its controlled directory alive for the suite.
  late Directory logDir;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  setUpAll(() {
    logDir = Directory.systemTemp.createTempSync('google_play_test_logs_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathChannel, (call) async => logDir.path);
  });
  tearDownAll(() async {
    await AppLogger.instance.flush();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathChannel, null);
    logDir.deleteSync(recursive: true);
  });
  late SharedPreferences prefs;
  late _Repo repo;
  late _App app;
  late _Publisher publisher;
  late GooglePlayController play;
  late Directory dir;
  late File aab;
  final first = _profile('com.example.first');
  final second = _profile('com.example.second');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repo = _Repo();
    app = _App(repo, prefs)..seed([first, second]);
    publisher = _Publisher();
    dir = Directory.systemTemp.createTempSync('google_play_integration_');
    // Controller checks extension/length; ZIP validation belongs to publisher
    // unit tests. No real application bundle is uploaded here.
    aab = File('${dir.path}/local.aab')..writeAsBytesSync([1, 2, 3]);
    play = GooglePlayController(publisher: publisher, prefs: prefs, app: app, profile: first);
    await _tick();
  });

  tearDown(() async {
    await AppLogger.instance.flush();
    if (play.mounted) play.dispose();
    if (app.mounted) app.dispose();
    dir.deleteSync(recursive: true);
  });

  test('APK and AAB file, notes, modes and selected markets are independent', () async {
    await app.pickApk('virtual.apk');
    app.setUpdateDesc('domestic notes');
    app.setUploadOnly(true);
    await play.pickAab(aab.path);
    expect(play.state.path, aab.path);
    expect(play.state.size, 3);
    expect(play.state.uploadOnly, isFalse);
    await play.configure(uploadOnly: true);
    app.setUploadOnly(false);
    expect(play.state.uploadOnly, isTrue);
    expect(app.state.apk!.filePath, 'virtual.apk');
    expect(app.state.updateDesc, 'domestic notes');
    expect(app.state.selectedMarkets, {MarketType.honor});
    play.clearFile();
    expect(play.state.path, isNull);
    expect(app.state.apk, isNotNull);
    await play.pickAab(aab.path);
    app.clearApk();
    expect(play.state.path, aab.path);
    await expectLater(play.pickAab('not-an-aab.apk'), throwsA(isA<GooglePlayPublisherException>()));
    expect(play.state.path, aab.path);
  });

  test('Google Play excluded from APK selectable, defaults and execution targets', () async {
    expect(first.configuredMarkets, contains(MarketType.googlePlay));
    expect(app.state.selectableMarkets, {MarketType.honor});
    await app.pickApk('virtual.apk');
    expect(app.state.selectedMarkets, {MarketType.honor});
    app.selectAllMarkets();
    expect(app.state.selectedMarkets, {MarketType.honor});
    app.toggleMarket(MarketType.googlePlay, true);
    expect(app.state.uploadableSelectedMarkets, [MarketType.honor]);
    app.invertMarketSelection();
    expect(app.state.selectedMarkets, isEmpty);
    app.setUploadOnly(true);
    await app.pickApk('virtual.apk');
    expect(app.state.selectedMarkets, {MarketType.honor});
  });

  test('package switch clears Play file and restores per-package track/language', () async {
    await play.configure(track: 'production', language: 'en-US', fraction: .2, uploadOnly: true);
    await play.pickAab(aab.path);
    play.changeProfile(second);
    await _tick();
    expect(play.state.packageName, second.packageName);
    expect(play.state.path, isNull);
    expect(play.state.size, isNull);
    expect(play.state.track, 'internal');
    expect(play.state.language, 'zh-CN');
    expect(play.state.fraction, isNull);
    expect(play.state.uploadOnly, isFalse);
    await play.configure(track: 'closed-qa', language: 'ja-JP');
    play.changeProfile(first);
    await _tick();
    expect(play.state.track, 'production');
    expect(play.state.language, 'en-US');
    expect(play.state.path, isNull);
    play.changeProfile(second);
    await _tick();
    expect(play.state.track, 'closed-qa');
    expect(play.state.language, 'ja-JP');
  });

  test('completed remains raw status, with preferred-language notes and no review claim', () async {
    publisher.releases = const [
      GooglePlayRelease(
        status: 'completed',
        name: 'release 9',
        versionCodes: ['9'],
        notes: [
          GooglePlayReleaseNote(language: 'en-US', text: 'English'),
          GooglePlayReleaseNote(language: 'zh-CN', text: '中文'),
        ],
      ),
    ];
    await play.refresh(force: true);
    final status = play.state.status!;
    expect(status.rawStatus, 'completed');
    expect(status.status, isNot(ReviewStatus.published));
    expect(status.status, isNull);
    expect(status.auditOpinion, isNull);
    expect(status.updatedAt, isNull);
    expect(status.versionCode, 9);
    expect(status.updateDesc, '中文');
    expect(publisher.queries.last.json, _json);
  });

  test('late old-package query cannot overwrite current package or refreshing flag', () async {
    publisher.holdQueries = true;
    final oldRefresh = play.refresh(force: true);
    final old = publisher.queries.last;
    play.changeProfile(second);
    await _tick();
    final current = publisher.queries.last;
    expect(current.package, second.packageName);
    old.result.complete(const GooglePlayTrackStatus(track: 'internal', found: false));
    await oldRefresh;
    expect(play.state.status, isNull);
    expect(play.state.refreshing, isTrue);
    current.result.complete(const GooglePlayTrackStatus(track: 'internal'));
    await _tick();
    expect(play.state.status!.rawStatus, '轨道暂无发布');
    expect(play.state.refreshing, isFalse);
  });

  test('late old-track query discarded even after new-track response arrives', () async {
    publisher.holdQueries = true;
    final oldRefresh = play.refresh(force: true);
    final old = publisher.queries.last;
    final configuration = play.configure(track: 'beta');
    final current = publisher.queries.last;
    expect(current.options.track, 'beta');
    current.result.complete(
      const GooglePlayTrackStatus(
        track: 'beta',
        releases: [GooglePlayRelease(status: 'inProgress')],
      ),
    );
    await configuration;
    old.result.complete(
      const GooglePlayTrackStatus(
        track: 'internal',
        releases: [GooglePlayRelease(status: 'completed')],
      ),
    );
    await oldRefresh;
    expect(play.state.track, 'beta');
    expect(play.state.status!.rawStatus, 'inProgress');
    expect(play.state.refreshing, isFalse);
  });

  test('publishing locks profile/credentials, ignores duplicate, passes notes and rollout', () async {
    await play.pickAab(aab.path);
    await play.configure(track: 'production', language: 'en-US', fraction: .25);
    final pending = play.publish('Play release notes');
    expect(play.state.busy, isTrue);
    expect(app.state.playUploading, isTrue);
    expect(app.state.publishing, isTrue);
    app.selectProfile(second.packageName);
    expect(app.state.selectedPackageName, first.packageName);
    await expectLater(app.saveProfile(second), throwsStateError);
    await expectLater(app.importProfile(second), throwsStateError);
    await expectLater(app.deleteProfile(first.packageName), throwsStateError);
    expect(repo.writes, 0);
    await play.publish('duplicate');
    await play.configure(track: 'beta', uploadOnly: true);
    play.clearFile();
    expect(publisher.publishes, hasLength(1));
    final call = publisher.publishes.single;
    expect(call.package, first.packageName);
    expect(call.json, _json);
    expect(call.path, aab.path);
    expect(call.notes, 'Play release notes');
    expect(call.options.track, 'production');
    expect(call.options.language, 'en-US');
    expect(call.options.rolloutFraction, .25);
    expect(call.options.draft, isFalse);
    expect(call.uploadOnly, isFalse);
    call.result.complete(const GooglePlayPublishResult(track: 'production', versionCode: 42, status: 'inProgress'));
    await pending;
    expect(play.state.busy, isFalse);
    expect(app.state.playUploading, isFalse);
    expect(play.state.message, contains('versionCode 42'));
    expect(play.state.message, contains('Play Console'));
    app.selectProfile(second.packageName);
    expect(app.state.selectedPackageName, second.packageName);
    await app.saveProfile(second);
    expect(repo.writes, 1);
  });

  test('uncertain commit stays locked through refresh/configure until explicit acknowledgement', () async {
    await play.pickAab(aab.path);
    final pending = play.publish('notes');
    publisher.publishes.last.result.completeError(const GooglePlayPublisherException('核实提交结果', commitMayHaveSucceeded: true));
    await pending;
    expect(play.state.uncertainCommit, isTrue);
    expect(play.state.failed, isTrue);
    expect(play.state.busy, isFalse);
    expect(app.state.playUploading, isFalse);
    await play.refresh(force: true);
    await play.configure(language: 'en-US', uploadOnly: true);
    await play.publish('must not retry');
    expect(publisher.publishes, hasLength(1));
    expect(play.state.uncertainCommit, isTrue);
    play.acknowledgeCommitChecked();
    expect(play.state.uncertainCommit, isFalse);
    final retry = play.publish('checked');
    expect(publisher.publishes, hasLength(2));
    final call = publisher.publishes.last;
    expect(call.uploadOnly, isTrue);
    expect(call.options.draft, isTrue);
    call.result.complete(const GooglePlayPublishResult(track: 'internal', versionCode: 43, status: 'draft'));
    await retry;
    expect(play.state.message, contains('草稿已保存'));
  });

  test('unexpected publisher/query errors sanitized and both busy flags clear in finally', () async {
    await play.pickAab(aab.path);
    publisher.queryError = StateError('private query details');
    final pending = play.publish('notes');
    publisher.publishes.last.result.completeError(StateError('private publish details'));
    await pending;
    expect(play.state.busy, isFalse);
    expect(app.state.playUploading, isFalse);
    expect(play.state.refreshing, isFalse);
    expect(play.state.failed, isTrue);
    expect(play.state.uncertainCommit, isFalse);
    expect(play.state.message, isNot(contains('private')));
    expect(play.state.status!.ok, isFalse);
    expect(play.state.status!.error, isNot(contains('private')));
    final retry = play.publish('retry permitted');
    expect(publisher.publishes, hasLength(2));
    publisher.publishes.last.result.completeError(const GooglePlayPublisherException('safe error'));
    await retry;
    expect(play.state.message, 'safe error');
  });

  test('invalid rollout rejected before publisher or app busy state', () async {
    await play.pickAab(aab.path);
    await play.configure(track: 'production', fraction: 1);
    await play.publish('notes');
    expect(publisher.publishes, isEmpty);
    expect(play.state.failed, isTrue);
    expect(play.state.busy, isFalse);
    expect(app.state.playUploading, isFalse);
  });

  test('service account JSON split persistence and import/export round trip', () async {
    final storage = ProfileRepository(SecretStore(baseDir: dir), baseDir: dir);
    await storage.saveAll([first]);
    final plainText = File('${dir.path}/app_profiles.json').readAsStringSync();
    final plain = jsonDecode(plainText) as List;
    final key = MarketType.googlePlay.storageKey;
    expect(plain.single['markets'][key]['fields'], isEmpty);
    expect(plainText, isNot(contains('TEST ONLY')));
    final secrets = jsonDecode(File('${dir.path}/market_credentials.json').readAsStringSync()) as Map;
    expect(secrets['${first.packageName}::$key']['serviceAccountJson'], _json);
    final fresh = ProfileRepository(SecretStore(baseDir: dir), baseDir: dir);
    final loaded = (await fresh.loadAll()).single;
    expect(loaded.credential(MarketType.googlePlay).fields['serviceAccountJson'], _json);
    final exported = ProfileTransfer.encode(loaded);
    expect((jsonDecode(exported) as Map)['profile']['markets'][key]['fields']['serviceAccountJson'], _json);
    final imported = ProfileTransfer.decode(exported);
    expect(imported.credential(MarketType.googlePlay).isConfigured, isTrue);
    await fresh.upsertProfile(imported);
    expect((await fresh.loadAll()).single.credential(MarketType.googlePlay).fields['serviceAccountJson'], _json);
    await fresh.upsertProfile(imported.withCredential(MarketType.googlePlay, MarketCredential.empty(MarketType.googlePlay)));
    expect((await fresh.loadAll()).single.credential(MarketType.googlePlay).hasAnyValue, isFalse);
    expect((jsonDecode(File('${dir.path}/market_credentials.json').readAsStringSync()) as Map)['${first.packageName}::$key'], isNot(contains('serviceAccountJson')));
  });

  testWidgets('top tabs preserve files, forms, options, scroll and running tasks without remounting', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await app.pickApk('virtual.apk');
      app.setUploadOnly(true);
      await play.pickAab(aab.path);
      await play.configure(track: 'production', fraction: 0.1);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
          googlePlayControllerProvider.overrideWith((ref) => play),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MarketStatusCard), findsNWidgets(5));
    expect(find.byType(UploadPanel), findsOneWidget);
    expect(find.byType(GooglePlayPanel), findsNothing);
    final domesticState = tester.state(find.byType(UploadPanel));
    final domesticNotes = find.byType(TextField).first;
    await tester.ensureVisible(domesticNotes);
    await tester.enterText(domesticNotes, '国内更新说明');
    final domesticScroll = Scrollable.of(tester.element(find.byType(UploadPanel))).position;
    domesticScroll.jumpTo(70);
    await tester.pump();
    final offset = domesticScroll.pixels;
    final markets = {...app.state.selectedMarkets};

    await tester.tap(find.widgetWithText(Tab, 'Google Play'));
    await tester.pumpAndSettle();
    expect(find.byType(MarketStatusCard), findsOneWidget);
    expect(find.byType(UploadPanel), findsNothing);
    expect(find.byType(GooglePlayPanel), findsOneWidget);
    final googleState = tester.state(find.byType(GooglePlayPanel));
    expect(tester.widget<UploadPanel>(find.byType(UploadPanel, skipOffstage: false)).active, isFalse);
    final googleNotes = find.byKey(const ValueKey('google_play_notes'));
    await tester.ensureVisible(googleNotes);
    await tester.enterText(googleNotes, 'Google Play 更新说明内容');
    final language = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == '更新说明语言');
    await tester.ensureVisible(language);
    await tester.enterText(language, 'en-US');
    final fraction = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == '发布比例（%）');
    await tester.ensureVisible(fraction);
    await tester.enterText(fraction, '25');

    late Future<void> pending;
    await tester.runAsync(() async {
      pending = play.publish('任务说明');
    });
    await tester.pump();
    expect(play.state.busy, isTrue);
    await tester.tap(find.widgetWithText(Tab, '国内市场'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.state(find.byType(UploadPanel)), same(domesticState));
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '国内更新说明');
    expect(domesticScroll.pixels, offset);
    expect(app.state.apk!.filePath, 'virtual.apk');
    expect(app.state.selectedMarkets, markets);
    expect(app.state.uploadOnly, isTrue);
    expect(play.state.busy, isTrue);

    await tester.tap(find.widgetWithText(Tab, 'Google Play'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.state(find.byType(GooglePlayPanel)), same(googleState));
    expect(tester.widget<TextField>(googleNotes).controller!.text, 'Google Play 更新说明内容');
    expect(tester.widget<TextField>(fraction).controller!.text, '25');
    expect(play.state.path, aab.path);
    expect(play.state.track, 'production');
    expect(play.state.language, 'en-US');
    expect(play.state.uploadOnly, isFalse);
    expect(publisher.publishes, hasLength(1));
    await tester.runAsync(() async {
      publisher.publishes.single.result.complete(const GooglePlayPublishResult(track: 'production', versionCode: 8, status: 'inProgress'));
      await pending;
    });
    await tester.pumpAndSettle();
    expect(play.state.busy, isFalse);
    expect(play.state.message, contains('versionCode 8'));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => AppLogger.instance.flush());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panel exposes AAB-only controls and draft mode without changing APK mode', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
          googlePlayControllerProvider.overrideWith((ref) => play),
        ],
        child: MaterialApp(
          home: const Scaffold(body: SingleChildScrollView(child: GooglePlayPanel())),
        ),
      ),
    );
    expect(find.text('拖入 AAB 或点击选择文件'), findsOneWidget);
    expect(find.textContaining('仅支持 .aab'), findsOneWidget);
    expect(find.text('提交到 Google Play 的版本说明，建议填写'), findsOneWidget);
    expect(find.text('发布设置'), findsOneWidget);
    final submit = find.widgetWithText(FilledButton, '上传 AAB 并提交发布');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.ensureVisible(find.text('仅上传到草稿'));
    await tester.tap(find.text('仅上传到草稿'));
    await tester.pumpAndSettle();
    expect(play.state.uploadOnly, isTrue);
    expect(app.state.uploadOnly, isFalse);
    expect(find.text('上传 AAB 并保存草稿'), findsOneWidget);
    await tester.runAsync(() => AppLogger.instance.flush());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('switching staged production to a typed custom track clears rollout before direct publish', (tester) async {
    await tester.runAsync(() async {
      await play.pickAab(aab.path);
      await play.configure(track: 'production', fraction: 0.1);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
          googlePlayControllerProvider.overrideWith((ref) => play),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: GooglePlayPanel())),
        ),
      ),
    );
    final track = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(track);
    await tester.tap(track);
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义已有封闭测试轨道').last);
    await tester.pumpAndSettle();
    final custom = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == '已有轨道 ID');
    await tester.ensureVisible(custom);
    await tester.enterText(custom, 'team-closed');
    final submit = find.widgetWithText(FilledButton, '上传 AAB 并提交发布');
    await tester.ensureVisible(submit);
    await tester.runAsync(() => tester.tap(submit));
    await tester.pump();
    await tester.pump();
    expect(publisher.publishes, hasLength(1));
    final call = publisher.publishes.single;
    expect(call.options.track, 'team-closed');
    expect(call.options.rolloutFraction, isNull);
    expect(play.state.fraction, isNull);
    await tester.runAsync(() async {
      call.result.complete(const GooglePlayPublishResult(track: 'team-closed', versionCode: 8, status: 'completed'));
      await _tick();
      await AppLogger.instance.flush();
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => AppLogger.instance.flush());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('production confirmation can cancel without submitting and shows package/file/fraction', (tester) async {
    await tester.runAsync(() async {
      await play.pickAab(aab.path);
      await play.configure(track: 'production', fraction: 0.1);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
          googlePlayControllerProvider.overrideWith((ref) => play),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: GooglePlayPanel())),
        ),
      ),
    );
    final submit = find.widgetWithText(FilledButton, '上传 AAB 并提交发布');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('确认 Google Play 正式版发布'), findsOneWidget);
    expect(find.textContaining('包名：com.example.first'), findsOneWidget);
    expect(find.textContaining('文件：local.aab'), findsOneWidget);
    expect(find.textContaining('分阶段 10.00%'), findsOneWidget);
    expect(publisher.publishes, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(publisher.publishes, isEmpty);
    expect(play.state.busy, isFalse);
    await tester.runAsync(() => AppLogger.instance.flush());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panel uncertain-commit warning disables retry until acknowledgement', (tester) async {
    await tester.runAsync(() async {
      await play.pickAab(aab.path);
      final pending = play.publish('notes');
      publisher.publishes.last.result.completeError(const GooglePlayPublisherException('请先核实', commitMayHaveSucceeded: true));
      await pending;
      await AppLogger.instance.flush();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appControllerProvider.overrideWith((ref) => app),
          googlePlayControllerProvider.overrideWith((ref) => play),
        ],
        child: MaterialApp(
          home: const Scaffold(body: SingleChildScrollView(child: GooglePlayPanel())),
        ),
      ),
    );
    final submit = find.widgetWithText(FilledButton, '上传 AAB 并提交发布');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final acknowledge = find.text('已在 Play Console 核实提交结果，解除重试锁定');
    await tester.ensureVisible(acknowledge);
    await tester.tap(acknowledge);
    await tester.pumpAndSettle();
    expect(play.state.uncertainCommit, isFalse);
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    expect(publisher.publishes, hasLength(1), reason: 'Acknowledgement must not automatically retry');
    await tester.runAsync(() => AppLogger.instance.flush());
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
