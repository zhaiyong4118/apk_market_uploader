/// Google Play options are independent of the APK market orchestrator.
class GooglePlayReleaseOptions {
  const GooglePlayReleaseOptions({
    this.track = 'production',
    this.language = 'zh-CN',
    this.rolloutFraction,
    this.draft = false,
    this.releaseName,
  });

  final String track;
  final String language;
  final double? rolloutFraction;
  final bool draft;

  /// 发布版本名称；为空时发布器退回使用上传返回的 versionCode。
  final String? releaseName;

  void validate() {
    if (track.trim().isEmpty) {
      throw const GooglePlayPublisherException('请选择 Google Play 目标轨道。');
    }
    // BCP-47 style language tags, including script and region subtags.
    if (!RegExp(r'^[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*$').hasMatch(language)) {
      throw const GooglePlayPublisherException('更新说明语言格式无效，例如 zh-CN。');
    }
    final fraction = rolloutFraction;
    if (fraction != null && (track != 'production' || !fraction.isFinite || fraction <= 0 || fraction >= 1)) {
      throw const GooglePlayPublisherException('分阶段比例仅适用于 production，且必须大于 0、小于 1。');
    }
  }
}

class GooglePlayReleaseNote {
  const GooglePlayReleaseNote({this.language, this.text});
  final String? language;
  final String? text;
}

/// Raw API state: completed is NOT proof of publication, and inProgress does
/// NOT mean reviewing. Review decisions remain in Play Console.
class GooglePlayRelease {
  const GooglePlayRelease({
    this.status,
    this.name,
    this.versionCodes = const [],
    this.notes = const [],
    this.userFraction,
  });
  final String? status;
  final String? name;
  final List<String> versionCodes;
  final List<GooglePlayReleaseNote> notes;
  final double? userFraction;
}

class GooglePlayTrackStatus {
  const GooglePlayTrackStatus({
    required this.track,
    this.found = true,
    this.releases = const [],
  });
  final String track;

  /// False when the application or target track was not found (HTTP 404).
  final bool found;
  final List<GooglePlayRelease> releases;
}

class GooglePlayPublishResult {
  const GooglePlayPublishResult({
    required this.track,
    required this.versionCode,
    required this.status,
  });
  final String track;

  /// Authoritative version code returned by the bundle upload API.
  final int versionCode;

  /// Submitted release state, not an assertion about review/publication.
  final String status;
}

/// Contains only application-authored messages, never raw server/auth errors.
class GooglePlayPublisherException implements Exception {
  const GooglePlayPublisherException(this.message, {this.commitMayHaveSucceeded = false});
  final String message;
  final bool commitMayHaveSucceeded;

  @override
  String toString() => message;
}
