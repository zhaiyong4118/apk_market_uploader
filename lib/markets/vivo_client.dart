import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';
import 'signing/vivo_signer.dart';

/// vivo 开放平台 API 传包客户端。
///
/// 统一网关:https://developer-api.vivo.com.cn/router/rest,通过 `method`
/// 区分接口。签名:HMAC-SHA256(公共参数 + 业务参数按 ascii 排序),上传文件
/// 接口需剔除 `file` 参数再签名。
class VivoClient extends MarketClient {
  VivoClient(super.credential, {required super.packageName, super.dio});

  static const _gateway = 'https://developer-api.vivo.com.cn/router/rest';
  static const _signer = VivoSigner();

  String get _accessKey => credential.value('accessKey') ?? '';
  String get _accessSecret => credential.value('accessSecret') ?? '';

  /// 组装公共参数并计算签名。[bizParams] 参与签名(除剔除项)。
  Map<String, dynamic> _buildParams(
    String method,
    Map<String, dynamic> bizParams, {
    Set<String> signExclude = const {},
  }) {
    final common = <String, dynamic>{
      'method': method,
      'access_key': _accessKey,
      'timestamp': '${DateTime.now().millisecondsSinceEpoch}',
      'format': 'json',
      'v': '1.0',
      'sign_method': 'hmac',
      'target_app_key': 'developer',
    };
    final all = {...common, ...bizParams};
    final forSign = Map<String, dynamic>.from(all)
      ..removeWhere((k, _) => signExclude.contains(k));
    final sign = _signer.sign(forSign, _accessSecret);
    return {...all, 'sign': sign};
  }

  @override
  Future<ApkStatus> queryStatus() async {
    final params = _buildParams(
      'app.query.app', // TODO(verify): 查询接口 method 名
      {'packageName': packageName},
    );
    final resp = await dio.post<Map<String, dynamic>>(
      _gateway,
      data: params,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final result = resp.data?['result'] as Map? ?? const {};
    return ApkStatus(
      market: type,
      ok: resp.data?['code'] == 0 || resp.data?['success'] == true,
      versionName: (result['versionName'] ?? result['updateVersion'])?.toString(),
      versionCode: int.tryParse('${result['versionCode'] ?? ''}'),
      status: _mapState(result['status'] ?? result['auditStatus']),
      updatedAt: (result['updateTime'] ?? result['onlineTime'])?.toString(),
      error: resp.data?['message']?.toString(),
    );
  }

  ReviewStatus _mapState(Object? state) {
    final s = state?.toString() ?? '';
    if (s.contains('审核通过') || s == '2') return ReviewStatus.approved;
    if (s.contains('驳回') || s == '3') return ReviewStatus.rejected;
    if (s.contains('审核中') || s == '1') return ReviewStatus.reviewing;
    return ReviewStatus.unknown;
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    final fileMd5 = apk.md5 ?? await md5File(apk.filePath);
    // 文件上传:剔除 file 参与签名
    final params = _buildParams(
      'app.file.upload', // TODO(verify): 文件上传 method 名
      {'packageName': packageName, 'fileMd5': fileMd5},
      signExclude: {'file'},
    );
    final form = FormData.fromMap({
      ...params,
      'file': await MultipartFile.fromFile(apk.filePath, filename: apk.fileName),
    });
    final resp = await dio.post<Map<String, dynamic>>(_gateway, data: form);
    final serial = (resp.data?['result'] as Map?)?['serial']?.toString() ??
        resp.data?['serial']?.toString();
    if (serial == null) return UploadResult.failed('上传失败: ${resp.data}');
    // 仅上传则到此为止;提审需要流水号 + apk md5 + versionCode。
    return UploadResult(
      ok: true,
      refId: serial,
      extra: {
        'fileMd5': fileMd5,
        if (apk.versionCode != null) 'versionCode': '${apk.versionCode}',
      },
    );
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    final extra = upload?.extra ?? const <String, String>{};
    final params = _buildParams(
      'app.sync.update.app', // 同步更新:直传流水号
      {
        'packageName': packageName,
        'apk': upload?.refId ?? '',
        'fileMd5': extra['fileMd5'] ?? '',
        if (extra['versionCode'] != null) 'versionCode': extra['versionCode'],
        'onlineType': 1, // 1=审核通过立即上架
        if (updateDesc != null && updateDesc.trim().isNotEmpty)
          'updateDesc': updateDesc,
      },
    );
    final resp = await dio.post<Map<String, dynamic>>(
      _gateway,
      data: params,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final ok = resp.data?['code'] == 0 || resp.data?['success'] == true;
    return ok
        ? SubmitResult(ok: true)
        : SubmitResult.failed('提交失败: ${resp.data}');
  }
}
