import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../markets/market_client_factory.dart';
import '../models/app_profile.dart';
import '../models/apk_info.dart';
import '../models/apk_status.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../models/upload_task.dart';
import '../services/apk_inspector.dart';
import '../services/app_logger.dart';
import '../services/upload_orchestrator.dart';
import '../storage/profile_repository.dart';
import '../storage/profile_transfer.dart';
import '../storage/secret_store.dart';

// ---- 基础设施 ----

final prefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('bootstrap 时覆盖'),
);
final secretStoreProvider = Provider((ref) => SecretStore());
final profileRepoProvider = Provider((ref) => ProfileRepository(ref.watch(secretStoreProvider)));
final apkInspectorProvider = Provider((ref) => ApkInspector());
final orchestratorProvider = Provider((ref) => UploadOrchestrator(ref.watch(apkInspectorProvider)));

final appControllerProvider = StateNotifierProvider<AppController, AppState>((ref) {
  return AppController(
    repo: ref.watch(profileRepoProvider),
    inspector: ref.watch(apkInspectorProvider),
    orchestrator: ref.watch(orchestratorProvider),
    prefs: ref.watch(prefsProvider),
  );
});

const _kLastProfile = 'last_selected_package';

String _xiaomiPendingKey(String packageName) => 'xiaomi_pending_$packageName';

String _updateDescKey(String packageName) => 'update_desc_$packageName';

/// 刷新防抖：全局或单市场刷新后 5 秒内不允许再次刷新。
const refreshCooldown = Duration(seconds: 5);

/// 全局状态控制器。
class AppController extends StateNotifier<AppState> {
  AppController({
    required this._repo,
    required this._inspector,
    required this._orchestrator,
    required this.prefs,
  }) : super(const AppState()) {
    load();
  }

  final ProfileRepository _repo;
  final ApkInspector _inspector;
  final UploadOrchestrator _orchestrator;
  final SharedPreferences prefs;

  final Map<MarketType, DateTime> _lastRefreshedAt = {};
  DateTime? _lastRefreshAllAt;

  /// 该市场是否已过刷新冷却期。
  bool canRefreshMarket(MarketType m) {
    final at = _lastRefreshedAt[m];
    return at == null || DateTime.now().difference(at) >= refreshCooldown;
  }

  /// 全部刷新是否已过冷却期。
  bool canRefreshAll() {
    final at = _lastRefreshAllAt;
    return at == null || DateTime.now().difference(at) >= refreshCooldown;
  }

  Future<void> load() async {
    state = state.copyWith(loadingProfiles: true);
    final profiles = await _repo.loadAll();
    final lastPkg = prefs.getString(_kLastProfile);
    final selected = profiles.any((p) => p.packageName == lastPkg) ? lastPkg : (profiles.isNotEmpty ? profiles.first.packageName : null);
    state = state.copyWith(
      profiles: profiles,
      selectedPackageName: selected,
      statuses: const {},
      tasks: const {},
      uploadOnly: prefs.getBool('upload_only') ?? false,
      updateDesc: _loadUpdateDesc(selected),
      loadingProfiles: false,
    );
    if (selected != null) refreshStatuses(force: true);
  }

  void selectProfile(String packageName) {
    if (state.publishing || packageName == state.selectedPackageName) return;
    prefs.setString(_kLastProfile, packageName);
    state = state.copyWith(
      selectedPackageName: packageName,
      statuses: const {},
      tasks: const {},
      clearApk: true,
      selectedMarkets: const {},
      updateDesc: _loadUpdateDesc(packageName),
    );
    refreshStatuses(force: true);
  }

  Future<void> saveProfile(AppProfile profile) async {
    _ensureProfileEditable();
    final list = [...state.profiles];
    final idx = list.indexWhere((p) => p.packageName == profile.packageName);
    if (idx >= 0) {
      list[idx] = profile;
    } else {
      list.add(profile);
    }
    await _repo.saveAll(list);
    state = state.copyWith(
      profiles: list,
      selectedPackageName: profile.packageName,
      statuses: const {},
      updateDesc: _loadUpdateDesc(profile.packageName),
    );
    await prefs.setString(_kLastProfile, profile.packageName);
    refreshStatuses(force: true);
  }

  /// 导出指定包的配置 JSON(含敏感字段,供跨机器迁移)。
  String exportProfileJson(String packageName) {
    final profile = state.profiles.firstWhere((p) => p.packageName == packageName);
    return ProfileTransfer.encode(profile);
  }

  /// 导入单个包配置;同名包已存在时覆盖。返回是否覆盖了已有配置。
  Future<bool> importProfile(AppProfile profile) async {
    _ensureProfileEditable();
    final replaced = state.profiles.any((p) => p.packageName == profile.packageName);
    await _repo.upsertProfile(profile);
    final list = [...state.profiles];
    final idx = list.indexWhere((p) => p.packageName == profile.packageName);
    if (idx >= 0) {
      list[idx] = profile;
    } else {
      list.add(profile);
    }
    state = state.copyWith(
      profiles: list,
      selectedPackageName: profile.packageName,
      statuses: const {},
      tasks: const {},
      clearApk: true,
      selectedMarkets: const {},
      updateDesc: _loadUpdateDesc(profile.packageName),
    );
    await prefs.setString(_kLastProfile, profile.packageName);
    refreshStatuses(force: true);
    return replaced;
  }

  Future<void> deleteProfile(String packageName) async {
    _ensureProfileEditable();
    final profile = state.profiles.firstWhere((p) => p.packageName == packageName);
    await _repo.removeProfile(profile);
    final remaining = state.profiles.where((p) => p.packageName != packageName).toList();
    final nextSel = remaining.isNotEmpty ? remaining.first.packageName : null;
    state = state.copyWith(
      profiles: remaining,
      selectedPackageName: nextSel,
      statuses: const {},
      tasks: const {},
      clearApk: true,
      updateDesc: _loadUpdateDesc(nextSel),
    );
    if (nextSel != null) {
      prefs.setString(_kLastProfile, nextSel);
      refreshStatuses(force: true);
    }
  }

  // ---- b: 状态查询 ----

  Future<ApkStatus> _queryMarket(
    AppProfile profile,
    MarketType m,
  ) async {
    final cred = profile.credential(m);
    if (!cred.isConfigured) {
      return ApkStatus(
        market: m,
        ok: false,
        error: cred.isIncomplete ? '缺少凭证：${cred.missingRequiredLabels.join('、')}' : '未配置',
      );
    }
    final client = createMarketClient(cred, packageName: profile.packageName);
    if (!client.supportsStatusQuery) {
      return ApkStatus.notSupported(m);
    }
    try {
      var result = await client.queryStatus();
      if (m == MarketType.xiaomi) {
        result = applyXiaomiPending(profile.packageName, result);
      }
      AppLogger.instance.log(
        'query',
        '${m.displayName} ok=${result.ok} status=${result.status?.name} '
            'v=${result.versionName}(${result.versionCode}) '
            'time=${result.updatedAt}'
            '${result.error == null ? '' : ' err=${result.error}'}',
      );
      return result;
    } catch (e) {
      final result = ApkStatus.failed(m, _err(e));
      AppLogger.instance.log('query', '${m.displayName} 异常: ${result.error}');
      return result;
    }
  }

  /// 刷新全部市场状态；[force] 用于内部流程(切换/保存配置等)绕过冷却期。
  Future<void> refreshStatuses({bool force = false}) async {
    if (!force && !canRefreshAll()) return;
    final profile = state.selectedProfile;
    if (profile == null) return;
    final now = DateTime.now();
    _lastRefreshAllAt = now;
    final eligible = kApkMarkets
        .where((m) => m.info.supportsApi && (force || canRefreshMarket(m)))
        .toList(growable: false);
    state = state.copyWith(refreshingStatus: true);
    final results = <MarketType, ApkStatus>{...state.statuses};
    await Future.wait(
      eligible.map((m) async {
        _lastRefreshedAt[m] = now;
        results[m] = await _queryMarket(profile, m);
      }),
    );
    if (state.selectedPackageName != profile.packageName) {
      state = state.copyWith(
        refreshingStatus: false,
        refreshingMarkets: const {},
      );
      return;
    }
    state = state.copyWith(statuses: results, refreshingStatus: false);
  }

  /// 刷新单个市场状态（5 秒内不可重复刷新）。
  Future<void> refreshMarketStatus(MarketType m) async {
    if (m == MarketType.googlePlay || !m.info.supportsApi || !canRefreshMarket(m)) return;
    final profile = state.selectedProfile;
    if (profile == null) return;
    _lastRefreshedAt[m] = DateTime.now();
    state = state.copyWith(
      refreshingMarkets: {...state.refreshingMarkets, m},
    );
    final result = await _queryMarket(profile, m);
    if (state.selectedPackageName != profile.packageName) {
      state = state.copyWith(
        refreshingMarkets: {...state.refreshingMarkets}..remove(m),
      );
      return;
    }
    state = state.copyWith(
      statuses: {...state.statuses, m: result},
      refreshingMarkets: {...state.refreshingMarkets}..remove(m),
    );
  }

  // ---- c/d: APK 选择与上传 ----

  Future<void> pickApk(String path) async {
    if (state.uploading) return;
    final info = await _inspector.inspect(path);
    final profile = state.selectedProfile;
    // 默认勾选:已配置且(非仅上传模式下)全部;仅上传模式过滤掉小米。
    final defaults = profile == null ? <MarketType>{} : profile.configuredMarkets.where((m) => kApkMarkets.contains(m) && (!state.uploadOnly || m.info.supportsUploadOnly)).toSet();
    state = state.copyWith(
      apk: info,
      tasks: const {},
      selectedMarkets: defaults,
    );
  }

  void clearApk() => state = state.copyWith(clearApk: true, tasks: const {});

  void updateApkMeta({String? packageName, String? versionName, int? versionCode}) {
    final apk = state.apk;
    if (apk == null) return;
    state = state.copyWith(
      apk: apk.copyWith(
        packageName: packageName,
        versionName: versionName,
        versionCode: versionCode,
      ),
    );
  }

  void toggleMarket(MarketType m, bool on) {
    final set = {...state.selectedMarkets};
    on ? set.add(m) : set.remove(m);
    state = state.copyWith(selectedMarkets: set);
  }

  /// 一键全选:选中当前可用的全部市场。
  void selectAllMarkets() {
    state = state.copyWith(selectedMarkets: {...state.selectableMarkets});
  }

  /// 一键反选:在可用市场范围内反转勾选。
  void invertMarketSelection() {
    final selectable = state.selectableMarkets;
    state = state.copyWith(
      selectedMarkets: selectable.difference(state.selectedMarkets).toSet(),
    );
  }

  void setUpdateDesc(String v) {
    state = state.copyWith(updateDesc: v);
    final pkg = state.selectedPackageName;
    if (pkg == null) return;
    if (v.isEmpty) {
      prefs.remove(_updateDescKey(pkg));
    } else {
      prefs.setString(_updateDescKey(pkg), v);
    }
  }

  /// 读取指定包上次填写的更新说明。
  String _loadUpdateDesc(String? packageName) {
    if (packageName == null) return '';
    return prefs.getString(_updateDescKey(packageName)) ?? '';
  }

  void setUploadOnly(bool v) {
    // 切到仅上传时,移除不支持的市场(小米)。
    var set = state.selectedMarkets;
    if (v) set = set.where((m) => m.info.supportsUploadOnly).toSet();
    state = state.copyWith(uploadOnly: v, selectedMarkets: set);
    prefs.setBool('upload_only', v);
  }

  Future<void> startUpload() async {
    if (state.uploading) return;
    final profile = state.selectedProfile;
    final apk = state.apk;
    if (profile == null || apk == null) return;
    final targets = state.uploadableSelectedMarkets;
    if (targets.isEmpty) return;

    final initialTasks = <MarketType, UploadTask>{
      for (final m in targets) m: UploadTask(market: m),
    };
    state = state.copyWith(uploading: true, tasks: initialTasks);

    final mode = state.uploadOnly ? UploadMode.uploadOnly : UploadMode.uploadAndSubmit;

    try {
      await _orchestrator.run(
        profile: profile,
        markets: targets,
        apk: apk,
        mode: mode,
        updateDesc: state.updateDesc,
        onTask: (task) {
          state = state.copyWith(
            tasks: {...state.tasks, task.market: task},
          );
          if (task.market == MarketType.xiaomi && task.state == UploadState.success) {
            _rememberXiaomiPending(profile.packageName, apk);
          }
        },
      );
    } finally {
      state = state.copyWith(uploading: false);
    }
    // 上传后刷新状态(支持查询的市场)
    refreshStatuses(force: true);
  }

  void setPlayUploading(bool value) => state = state.copyWith(playUploading: value);

  /// 记录本地上传成功的小米待审版本(/dev/query 不返回审核中版本号)。
  void _rememberXiaomiPending(String packageName, ApkInfo apk) {
    final data = jsonEncode({
      'versionName': apk.versionName,
      'versionCode': apk.versionCode,
    });
    prefs.setString(_xiaomiPendingKey(packageName), data);
  }

  Map<String, dynamic>? _readXiaomiPending(String packageName) {
    final raw = prefs.getString(_xiaomiPendingKey(packageName));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 小米审核中时用待审版本号展示；线上版本追平后清除本地记录。
  ApkStatus applyXiaomiPending(String packageName, ApkStatus online) {
    if (!online.ok) return online;
    var pending = _readXiaomiPending(packageName);
    if (online.status == ReviewStatus.reviewing) {
      // 审核由本工具记录之前发起(如旧版本上传)时,用当前选中 APK 的版本兜底并补记录。
      if (pending == null) {
        final apk = state.apk;
        if (apk != null &&
            apk.packageName == packageName &&
            apk.versionCode != null &&
            apk.versionCode! > (online.versionCode ?? 0)) {
          _rememberXiaomiPending(packageName, apk);
          pending = {
            'versionName': apk.versionName,
            'versionCode': apk.versionCode,
          };
        }
      }
      if (pending == null) return online;
      final pendingName = pending['versionName']?.toString();
      final pendingCode = int.tryParse('${pending['versionCode']}');
      return ApkStatus(
        market: online.market,
        ok: true,
        status: ReviewStatus.reviewing,
        versionName: pendingName ?? online.versionName,
        versionCode: pendingCode ?? online.versionCode,
        updatedAt: online.updatedAt,
        auditOpinion: online.auditOpinion,
        updateDesc: online.updateDesc,
      );
    }
    if (online.status == ReviewStatus.published && pending != null) {
      final pendingCode = int.tryParse('${pending['versionCode']}');
      if (pendingCode == null || (online.versionCode != null && online.versionCode! >= pendingCode)) {
        prefs.remove(_xiaomiPendingKey(packageName));
      }
    }
    return online;
  }

  void _ensureProfileEditable() {
    if (state.publishing) {
      throw StateError('发布进行中，请等待完成后再修改应用配置');
    }
  }

  String _err(Object e) {
    if (e is DioException) {
      final st = e.response?.statusCode;
      final data = e.response?.data;
      final parts = <String>[
        if (st != null) 'HTTP $st',
        if (e.message != null) e.message!,
        if (data != null) data.toString(),
        if (e.error != null) '${e.error}',
      ];
      if (parts.isNotEmpty) return parts.join(' | ');
      return '网络错误(${e.type.name})';
    }
    final s = e.toString();
    if (s.contains('SocketException') || s.contains('Failed host')) {
      return '网络错误(检查网络/代理)';
    }
    return s.replaceFirst('Exception: ', '');
  }
}

/// 便捷:读取某市场凭证用于配置页。
MarketCredential credentialOf(AppProfile? p, MarketType m) => p?.credential(m) ?? MarketCredential.empty(m);
