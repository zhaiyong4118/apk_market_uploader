import 'market_type.dart';

/// 市场侧审核状态。
enum ReviewStatus {
  unknown,
  notFound,
  reviewing,
  approved,
  rejected,
  published,
  draft,
}

extension ReviewStatusX on ReviewStatus {
  String get label => switch (this) {
    ReviewStatus.unknown => '未知',
    ReviewStatus.notFound => '未上架/未创建',
    ReviewStatus.reviewing => '审核中',
    ReviewStatus.approved => '审核通过',
    ReviewStatus.rejected => '审核驳回',
    ReviewStatus.published => '已上架',
    ReviewStatus.draft => '草稿',
  };
}

/// 分市场读取到的最新状态(b)。
class ApkStatus {
  const ApkStatus({
    required this.market,
    required this.ok,
    this.versionName,
    this.versionCode,
    this.status,
    this.rawStatus,
    this.updatedAt,
    this.auditOpinion,
    this.updateDesc,
    this.error,
  });

  final MarketType market;

  /// 查询是否成功。
  final bool ok;
  final String? versionName;
  final int? versionCode;
  final ReviewStatus? status;

  /// 发布轨道状态；不代表审核通过或已上架。
  final String? rawStatus;

  /// 上架/更新日期(原始字符串或时间)。
  final String? updatedAt;

  /// 审核意见(若接口返回)。
  final String? auditOpinion;

  /// 当前版本的更新说明(若接口返回)。
  final String? updateDesc;

  /// 失败原因。
  final String? error;

  factory ApkStatus.notSupported(MarketType market) => ApkStatus(
    market: market,
    ok: false,
    error: '该市场未开放审核状态查询接口,请前往后台查看',
  );

  factory ApkStatus.failed(MarketType market, String error) => ApkStatus(market: market, ok: false, error: error);
}
