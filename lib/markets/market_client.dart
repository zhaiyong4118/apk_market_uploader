import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';

/// 上传(传包)结果;[refId] 为后续提审所需的引用(如流水号/objectId)。
class UploadResult {
  const UploadResult({
    required this.ok,
    this.refId,
    this.extra,
    this.error,
  });
  final bool ok;

  /// 主引用:objectId / 流水号 / fileUrl 等。
  final String? refId;

  /// 提审可能需要的附加数据(如 md5、versionCode)。
  final Map<String, String>? extra;
  final String? error;

  factory UploadResult.failed(String error) =>
      UploadResult(ok: false, error: error);
}

/// 提交审核结果。
class SubmitResult {
  const SubmitResult({required this.ok, this.error});
  final bool ok;
  final String? error;

  factory SubmitResult.failed(String error) =>
      SubmitResult(ok: false, error: error);
}

/// 各市场客户端统一接口。
///
/// 实现按官方文档的鉴权与流程,差异由 [supportsStatusQuery] /
/// [supportsUploadOnly] 暴露给上层 UI 与编排器。
abstract class MarketClient {
  MarketClient(this.credential, {required this.packageName, Dio? dio})
      : dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 120),
              responseType: ResponseType.json,
            ));

  final MarketCredential credential;
  final Dio dio;

  MarketType get type => credential.type;
  MarketInfo get info => credential.info;

  /// 应用真实包名(用于跳转后台定位)。
  final String packageName;

  bool get supportsStatusQuery => info.supportsStatusQuery;
  bool get supportsUploadOnly => info.supportsUploadOnly;

  /// e: 跳转后台。
  String buildWebConsoleUrl() => info.consoleUrlBuilder(packageName);

  /// b: 查询最新状态(不支持的市场应返回 [ApkStatus.notSupported])。
  Future<ApkStatus> queryStatus();

  /// c/d: 上传 APK。[apk] 已包含本地路径;摘要由客户端按需计算。
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc});

  /// c: 提交审核;[upload] 为上一步上传结果(部分市场需要引用)。
  Future<SubmitResult> submitReview({String? updateDesc, UploadResult? upload});
}
