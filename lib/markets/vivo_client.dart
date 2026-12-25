import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';
import 'signing/vivo_signer.dart';

/// vivo 开放平台 API 传包客户端。
///
/// 统一网关:https://developer-api.vivo.com.cn/router/rest,通过 `method`
/// 区分接口。签名:HMAC-SHA256(公共参数 + 业务参数按 ascii 排序拼成
/// `k=v&k=v`),上传文件接口需剔除 `file` 参数再签名。
/// 接口:app.query.details / app.upload.apk.app / app.sync.update.app。
class VivoClient extends MarketClient {
  VivoClient(super.credential, {required super.packageName, super.dio});

  static const _gateway = 'https://developer-api.vivo.com.cn/router/rest';
  static const _signer = VivoSigner();

  String get _accessKey => credential.value('accessKey') ?? '';
  String get _accessSecret => credential.value('accessSecret') ?? '';

  /// vivo 网关响应不带 Content-Type,dio 不会自动解析 JSON;
  /// 统一以纯文本接收后手动解码。
  Map<String, dynamic> _parseBody(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      final preview = raw.length > 200 ? '${raw.substring(0, 200)}…' : raw;
      throw Exception('vivo 返回非 JSON 内容: $preview');
    }
  }

  Future<Map<String, dynamic>> _postParams(Map<String, dynamic> params) async {
    final resp = await dio.post<String>(
      _gateway,
      data: params,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
      ),
    );
    return _parseBody(resp.data);
  }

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

  /// 业务成功判定:code 为 0 且 subCode 为 0/缺省(业务错误以 subCode 返回)。
  bool _isOk(Map<String, dynamic> data) {
    final code = data['code'];
    final sub = data['subCode'];
    if (code != 0 && code != '0') return false;
    return sub == null || sub == 0 || sub == '0';
  }

  String _errorOf(Map<String, dynamic> data) {
    final code = data['subCode'] ?? data['code'] ?? '';
    final msg = data['msg'] ?? data['message'] ?? '';
    return '($code) $msg'.trim();
  }

  @override
  Future<ApkStatus> queryStatus() async {
    final params = _buildParams(
      'app.query.details',
      {'packageName': packageName},
    );
    final data = await _postParams(params);
    if (!_isOk(data)) {
      return ApkStatus.failed(type, '查询 vivo 应用详情失败${_errorOf(data)}');
    }
    final result = (data['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ApkStatus(
      market: type,
      ok: true,
      versionName: result['versionName']?.toString(),
      versionCode: int.tryParse('${result['versionCode'] ?? ''}'),
      status: _mapStatus(result['status'], result['saleStatus']),
      updatedAt:
          (result['updateTime'] ?? result['scheOnlineTime'])?.toString(),
      auditOpinion: result['unPassReason']?.toString(),
      updateDesc: result['updateDesc']?.toString(),
    );
  }

  /// status(审核状态):1 草稿/2 待审核/3 审核通过/4 审核不通过/5 撤销审核;
  /// saleStatus(上架状态):0 待上架/1 已上架/2 已下架。
  ReviewStatus _mapStatus(Object? auditStatus, Object? saleStatus) {
    final s = int.tryParse('${auditStatus ?? ''}');
    final sale = int.tryParse('${saleStatus ?? ''}');
    switch (s) {
      case 1:
      case 5:
        return ReviewStatus.draft;
      case 2:
        return ReviewStatus.reviewing;
      case 3:
        switch (sale) {
          case 1:
            return ReviewStatus.published;
          case 2:
            return ReviewStatus.notFound;
          default:
            return ReviewStatus.approved;
        }
      case 4:
        return ReviewStatus.rejected;
      default:
        return ReviewStatus.unknown;
    }
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    final fileMd5 = apk.md5 ?? await md5File(apk.filePath);
    // 文件上传:剔除 file 参与签名
    final params = _buildParams(
      'app.upload.apk.app',
      {'packageName': packageName, 'fileMd5': fileMd5},
      signExclude: {'file'},
    );
    final form = FormData.fromMap({
      ...params,
      'file': await MultipartFile.fromFile(apk.filePath, filename: apk.fileName),
    });
    final resp = await dio.post<String>(
      _gateway,
      data: form,
      options: Options(responseType: ResponseType.plain),
    );
    final data = _parseBody(resp.data);
    final result = (data['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final serial = result['serialnumber']?.toString();
    if (serial == null || serial.isEmpty) {
      return UploadResult.failed('上传失败${_errorOf(data)}');
    }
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
    final versionCode = extra['versionCode'];
    if (versionCode == null || versionCode.isEmpty) {
      return SubmitResult.failed('提交失败: 缺少 versionCode');
    }
    final params = _buildParams(
      'app.sync.update.app',
      {
        'packageName': packageName,
        'apk': upload?.refId ?? '',
        'fileMd5': extra['fileMd5'] ?? '',
        'versionCode': versionCode,
        'onlineType': 1, // 1=实时上架
        if (updateDesc != null && updateDesc.trim().isNotEmpty)
          'updateDesc': updateDesc.trim(),
      },
    );
    final data = await _postParams(params);
    return _isOk(data)
        ? SubmitResult(ok: true)
        : SubmitResult.failed('提交失败${_errorOf(data)}');
  }
}
