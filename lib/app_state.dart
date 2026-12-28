import 'models/app_profile.dart';
import 'models/apk_info.dart';
import 'models/apk_status.dart';
import 'models/market_type.dart';
import 'models/upload_task.dart';

/// 全局 UI 状态快照。
class AppState {
  const AppState({
    this.profiles = const [],
    this.selectedPackageName,
    this.statuses = const {},
    this.apk,
    this.selectedMarkets = const {},
    this.updateDesc = '',
    this.uploadOnly = false,
    this.tasks = const {},
    this.loadingProfiles = false,
    this.refreshingStatus = false,
    this.refreshingMarkets = const {},
    this.uploading = false,
    this.playUploading = false,
  });

  final List<AppProfile> profiles;
  final String? selectedPackageName;

  /// 当前包名下各市场查询到的状态(b)。
  final Map<MarketType, ApkStatus> statuses;

  final ApkInfo? apk;
  final Set<MarketType> selectedMarkets;
  final String updateDesc;

  /// d: 仅上传不提审。
  final bool uploadOnly;

  /// 上传进度。
  final Map<MarketType, UploadTask> tasks;

  final bool loadingProfiles;
  final bool refreshingStatus;

  /// 正在单独刷新的市场。
  final Set<MarketType> refreshingMarkets;
  final bool uploading;
  final bool playUploading;
  bool get publishing => uploading || playUploading;

  AppProfile? get selectedProfile {
    final pkg = selectedPackageName;
    if (pkg == null) return null;
    for (final p in profiles) {
      if (p.packageName == pkg) return p;
    }
    return null;
  }

  /// 是否可上传:已选包名 + 已选 APK + 至少一个合法勾选市场。
  bool get canUpload {
    final profile = selectedProfile;
    if (profile == null || apk == null || uploading) return false;
    final targets = uploadableSelectedMarkets;
    return targets.isNotEmpty;
  }

  /// 当前配置下可勾选的市场(凭证齐全,且符合仅上传模式)。
  Set<MarketType> get selectableMarkets {
    final profile = selectedProfile;
    if (profile == null) return const {};
    return {
      for (final m in profile.configuredMarkets)
        if (kApkMarkets.contains(m) && m.info.supportsApi && (!uploadOnly || m.info.supportsUploadOnly)) m,
    };
  }

  /// 勾选且凭证齐全、且符合当前模式的市场。
  List<MarketType> get uploadableSelectedMarkets {
    final selectable = selectableMarkets;
    return selectedMarkets.where(selectable.contains).toList(growable: false);
  }

  AppState copyWith({
    List<AppProfile>? profiles,
    String? selectedPackageName,
    Map<MarketType, ApkStatus>? statuses,
    ApkInfo? apk,
    bool clearApk = false,
    Set<MarketType>? selectedMarkets,
    String? updateDesc,
    bool? uploadOnly,
    Map<MarketType, UploadTask>? tasks,
    bool? loadingProfiles,
    bool? refreshingStatus,
    Set<MarketType>? refreshingMarkets,
    bool? uploading,
    bool? playUploading,
  }) {
    return AppState(
      profiles: profiles ?? this.profiles,
      selectedPackageName: selectedPackageName ?? this.selectedPackageName,
      statuses: statuses ?? this.statuses,
      apk: clearApk ? null : (apk ?? this.apk),
      selectedMarkets: selectedMarkets ?? this.selectedMarkets,
      updateDesc: updateDesc ?? this.updateDesc,
      uploadOnly: uploadOnly ?? this.uploadOnly,
      tasks: tasks ?? this.tasks,
      loadingProfiles: loadingProfiles ?? this.loadingProfiles,
      refreshingStatus: refreshingStatus ?? this.refreshingStatus,
      refreshingMarkets: refreshingMarkets ?? this.refreshingMarkets,
      uploading: uploading ?? this.uploading,
      playUploading: playUploading ?? this.playUploading,
    );
  }
}
