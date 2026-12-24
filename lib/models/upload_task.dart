import 'market_type.dart';

/// 单个市场上传任务的状态机。
enum UploadState { idle, uploading, uploaded, submitting, success, failed }

extension UploadStateX on UploadState {
  String get label => switch (this) {
        UploadState.idle => '待处理',
        UploadState.uploading => '上传中',
        UploadState.uploaded => '已上传',
        UploadState.submitting => '提交审核中',
        UploadState.success => '完成',
        UploadState.failed => '失败',
      };
}

/// 编排运行时对每个市场的进度记录。
class UploadTask {
  const UploadTask({
    required this.market,
    this.state = UploadState.idle,
    this.progress,
    this.message,
  });

  final MarketType market;
  final UploadState state;

  /// 0~1,未知为 null。
  final double? progress;
  final String? message;

  UploadTask copyWith({
    UploadState? state,
    double? progress,
    String? message,
  }) {
    return UploadTask(
      market: market,
      state: state ?? this.state,
      progress: progress ?? this.progress,
      message: message ?? this.message,
    );
  }
}

/// 上传动作类型。
enum UploadMode {
  /// c: 上传并提交审核。
  uploadAndSubmit,

  /// d: 仅上传不提审。
  uploadOnly,
}
