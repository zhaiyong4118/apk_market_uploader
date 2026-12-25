import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../markets/google_play_publisher.dart';
import '../models/apk_info.dart';
import '../models/apk_status.dart';
import '../models/app_profile.dart';
import '../models/market_type.dart';
import '../services/aab_inspector.dart';
import '../services/app_logger.dart';
import 'app_controller.dart';

final googlePlayPublisherProvider = Provider((ref) => GooglePlayPublisher());

final googlePlayControllerProvider = StateNotifierProvider<GooglePlayController, GooglePlayState>((ref) {
  final controller = GooglePlayController(
    publisher: ref.watch(googlePlayPublisherProvider),
    inspector: const AabInspector(),
    app: ref.read(appControllerProvider.notifier),
    profile: ref.read(appControllerProvider).selectedProfile,
  );
  ref.listen(appControllerProvider.select((s) => s.selectedProfile), (_, next) {
    controller.changeProfile(next);
  });
  return controller;
});

class GooglePlayState {
  const GooglePlayState({
    this.packageName,
    this.aab,
    this.uploadOnly = false,
    this.busy = false,
    this.refreshing = false,
    this.status,
    this.message,
    this.failed = false,
    this.uncertainCommit = false,
  });

  final String? packageName;

  /// 已选 AAB 及其本地解析结果。
  final ApkInfo? aab;
  final bool uploadOnly;
  final bool busy;
  final bool refreshing;
  final ApkStatus? status;
  final String? message;
  final bool failed;
  final bool uncertainCommit;

  /// 固定发布到正式版；不提供轨道、语言或分阶段比例选择。
  String get track => 'production';
  String get language => 'zh-CN';

  String? get path => aab?.filePath;
  int? get size => aab?.size;

  GooglePlayReleaseOptions get options => GooglePlayReleaseOptions(
    track: track,
    language: language,
    draft: uploadOnly,
    releaseName: releaseName,
  );

  /// 默认用本地解析的版本名作为发布版本名称，缺失时退回 versionCode。
  String? get releaseName {
    final name = aab?.versionName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final code = aab?.versionCode;
    return code == null ? null : '$code';
  }

  GooglePlayState copyWith({
    ApkInfo? aab,
    bool clearFile = false,
    bool? uploadOnly,
    bool? busy,
    bool? refreshing,
    ApkStatus? status,
    bool clearStatus = false,
    String? message,
    bool clearMessage = false,
    bool? failed,
    bool? uncertainCommit,
  }) => GooglePlayState(
    packageName: packageName,
    aab: clearFile ? null : aab ?? this.aab,
    uploadOnly: uploadOnly ?? this.uploadOnly,
    busy: busy ?? this.busy,
    refreshing: refreshing ?? this.refreshing,
    status: clearStatus ? null : status ?? this.status,
    message: clearMessage ? null : message ?? this.message,
    failed: failed ?? this.failed,
    uncertainCommit: uncertainCommit ?? this.uncertainCommit,
  );
}

class GooglePlayController extends StateNotifier<GooglePlayState> {
  GooglePlayController({
    required this.publisher,
    required this.app,
    this.inspector = const AabInspector(),
    AppProfile? profile,
  }) : super(const GooglePlayState()) {
    changeProfile(profile);
  }

  final GooglePlayPublisher publisher;
  final AabInspector inspector;
  final AppController app;
  AppProfile? _profile;
  int _generation = 0;
  DateTime? _lastRefresh;

  void changeProfile(AppProfile? profile) {
    if (identical(profile, _profile)) return;
    final changedPackage = profile?.packageName != _profile?.packageName;
    _profile = profile;
    _generation++;
    _lastRefresh = null;
    if (changedPackage) {
      state = GooglePlayState(packageName: profile?.packageName);
    } else {
      state = state.copyWith(clearStatus: true, refreshing: false);
    }
    Future.microtask(() {
      if (mounted) refresh(force: true);
    });
  }

  Future<void> pickAab(String path) async {
    if (state.busy) return;
    if (!path.toLowerCase().endsWith('.aab')) {
      throw const GooglePlayPublisherException('Google Play 发布栏仅接收 AAB 文件');
    }
    final generation = _generation;
    final info = await inspector.inspect(path);
    if (!mounted || generation != _generation || state.busy) return;
    state = state.copyWith(aab: info, clearMessage: true, failed: false);
  }

  void clearFile() {
    if (!state.busy) state = state.copyWith(clearFile: true, clearMessage: true);
  }

  Future<void> configure({bool? uploadOnly}) async {
    if (state.busy) return;
    state = state.copyWith(
      uploadOnly: uploadOnly,
      clearMessage: true,
      failed: false,
    );
  }

  Future<void> refresh({bool force = false}) async {
    if (state.busy || state.refreshing) return;
    if (!force && _lastRefresh != null && DateTime.now().difference(_lastRefresh!) < refreshCooldown) return;
    final profile = _profile;
    final json = profile?.credential(MarketType.googlePlay).fields['serviceAccountJson'];
    if (profile == null || json == null || json.trim().isEmpty) return;
    final generation = _generation;
    const options = GooglePlayReleaseOptions();
    _lastRefresh = DateTime.now();
    state = state.copyWith(refreshing: true);
    ApkStatus status;
    try {
      final result = await publisher.queryTrack(
        packageName: profile.packageName,
        serviceAccountJson: json,
        options: options,
      );
      final releases = result.releases;
      final pending = releases.where((r) => const {'draft', 'inProgress', 'halted'}.contains(r.status)).toList();
      final primary = pending.isNotEmpty ? pending.first : releases.firstOrNull;
      final codes = primary?.versionCodes ?? const <String>[];
      final notes = primary?.notes ?? const <GooglePlayReleaseNote>[];
      final preferred = notes.where((n) => n.language == options.language).toList();
      final displayName = primary?.name?.trim();
      status = ApkStatus(
        market: MarketType.googlePlay,
        ok: true,
        rawStatus: !result.found
            ? '应用/轨道未找到'
            : releases.isEmpty
            ? '轨道暂无发布'
            : releases.map((r) => r.status ?? 'unknown').toSet().join(' / '),
        versionName: '${options.track} · ${displayName == null || displayName.isEmpty ? (codes.isEmpty ? '-' : codes.join(' / ')) : displayName}',
        versionCode: codes.isEmpty ? null : int.tryParse(codes.last),
        updateDesc: (preferred.isNotEmpty ? preferred : notes).map((n) => n.text).whereType<String>().join('\n'),
      );
    } catch (e) {
      status = ApkStatus.failed(MarketType.googlePlay, _message(e));
    }
    if (!mounted || generation != _generation) return;
    state = state.copyWith(status: status, refreshing: false);
  }

  Future<void> publish(String releaseNotes) async {
    if (state.busy || state.refreshing || state.uncertainCommit) return;
    final profile = _profile;
    final path = state.path;
    if (profile == null || path == null) return;
    final json = profile.credential(MarketType.googlePlay).fields['serviceAccountJson'];
    if (json == null || json.trim().isEmpty) {
      state = state.copyWith(message: '请先配置 Google Play 服务账号 JSON', failed: true);
      return;
    }
    final options = state.options;
    try {
      options.validate();
    } catch (e) {
      state = state.copyWith(message: _message(e), failed: true);
      return;
    }
    state = state.copyWith(busy: true, failed: false, message: '正在上传 AAB 并保存/提交轨道变更…');
    app.setPlayUploading(true);
    AppLogger.instance.log('google-play', '开始 ${options.track} ${options.draft ? 'draft' : 'release'}');
    try {
      final result = await publisher.publish(
        packageName: profile.packageName,
        serviceAccountJson: json,
        aabPath: path,
        options: options,
        releaseNotes: releaseNotes,
        uploadOnly: options.draft,
      );
      if (mounted) {
        state = state.copyWith(
          message:
              '${result.track} · versionCode ${result.versionCode} · '
              '${result.status == 'draft' ? '草稿已保存' : '发布变更已提交'}。审核与实际可用情况请到 Play Console 查看。',
        );
      }
      AppLogger.instance.log('google-play', '已提交 ${result.track} ${result.versionCode} ${result.status}');
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          message: _message(e),
          failed: true,
          uncertainCommit: e is GooglePlayPublisherException && e.commitMayHaveSucceeded,
        );
      }
      AppLogger.instance.log('google-play', '发布未确认成功，请查看界面提示');
    } finally {
      app.setPlayUploading(false);
      if (mounted) {
        state = state.copyWith(busy: false);
        await refresh(force: true);
      }
    }
  }

  void acknowledgeCommitChecked() {
    if (!state.busy) state = state.copyWith(uncertainCommit: false, clearMessage: true);
  }

  String _message(Object e) => e is GooglePlayPublisherException ? e.message : 'Google Play 操作失败，请检查网络、凭证及 Play Console 应用权限';
}
