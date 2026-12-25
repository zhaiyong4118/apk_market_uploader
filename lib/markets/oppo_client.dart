import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'market_client.dart';

/// OPPO 开放平台 API 传包客户端。
///
/// 鉴权:client_id + client_secret 换 access_token(48h 有效),后续每个请求带
/// 公共参数 access_token/timestamp/api_sign。域名:
/// https://oop-openapi-cn.heytapmobi.com
class OppoClient extends MarketClient {
  OppoClient(super.credential, {required super.packageName, super.dio});

  static const _domain = 'https://oop-openapi-cn.heytapmobi.com';

  String get _clientId => credential.value('clientId') ?? '';
  String get _clientSecret => credential.value('clientSecret') ?? '';

  String? _token;
  int? _tokenExpire; // 秒级时间戳

  Future<String> _getToken() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (_token != null && _tokenExpire != null && now < _tokenExpire! - 60) {
      return _token!;
    }
    final resp = await dio.get<Map<String, dynamic>>(
      '$_domain/developer/v1/token',
      queryParameters: {'client_id': _clientId, 'client_secret': _clientSecret},
    );
    final data = resp.data?['data'] as Map?;
    final token = data?['access_token'] as String?;
    if (token == null || token.isEmpty) {
      final msg = data?['message']?.toString() ?? '${resp.data}';
      final hint = msg.contains('Client Id') || msg.contains('19个字符')
          ? '（当前填写 ${_clientId.length} 位；Client ID 为19位字符串，在「我的API → 客户端应用 → 选择应用」弹窗左下角「新建应用」创建 API 客户端后分配，不是应用列表里的 AppID/应用密钥）'
          : '';
      throw Exception('获取 OPPO token 失败: $msg$hint');
    }
    _token = token;
    _tokenExpire = (data?['expire_in'] as num?)?.toInt();
    return token;
  }

  /// 公共参数签名。
  ///
  /// TODO(verify): OPPO 的 `api_sign` 具体算法以官方文档为准;此处按
  /// "参数 ascii 升序拼 key=value,以 & 连接,再对 client_secret 做
  /// HMAC-SHA256 十六进制" 实现,若线上验签失败需据文档调整拼接/摘要方式。
  String _apiSign(Map<String, dynamic> params) {
    final keys = params.keys.toList()..sort();
    final joined = keys.map((k) => '$k=${params[k]}').join('&');
    final hmac = Hmac(sha256, utf8.encode(_clientSecret));
    return hmac.convert(utf8.encode(joined)).toString();
  }

  Future<Map<String, dynamic>> _commonParams() async {
    final token = await _getToken();
    final base = {
      'access_token': token,
      'timestamp': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
    };
    final sign = _apiSign({...base});
    return {...base, 'api_sign': sign};
  }

  @override
  Future<ApkStatus> queryStatus() async {
    final params = await _commonParams();
    final resp = await dio.get<Map<String, dynamic>>(
      '$_domain/app/v1/detail', // TODO(verify): 查询应用详情端点
      queryParameters: {...params, 'pkgName': packageName},
    );
    final data = resp.data?['data'] as Map? ?? const {};
    return ApkStatus(
      market: type,
      ok: (resp.data?['errno'] ?? -1) == 0,
      versionName: (data['versionName'] ?? data['updateVersion'])?.toString(),
      status: _mapState(data['status'] ?? data['auditStatus']),
      updatedAt: data['updateTime']?.toString(),
      auditOpinion: data['auditMessage']?.toString(),
      updateDesc: (data['updateDesc'] ?? data['versionDesc'])?.toString(),
      error: (resp.data?['errno'] ?? 0) == 0 ? null : resp.data?['error']?.toString(),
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
    // 1. 获取上传地址 + 一次性 sign
    final params = await _commonParams();
    final cfgResp = await dio.get<Map<String, dynamic>>(
      '$_domain/resource/v1/upload/get-upload-url',
      queryParameters: params,
    );
    final cfg = cfgResp.data?['data'] as Map?;
    final uploadUrl = cfg?['upload_url']?.toString();
    final oneTimeSign = cfg?['sign']?.toString();
    if (uploadUrl == null || oneTimeSign == null) {
      return UploadResult.failed('获取上传配置失败: ${cfgResp.data}');
    }
    // 2. multipart 上传(每个表单字段 charset=utf-8)
    final form = FormData.fromMap({
      'sign': oneTimeSign,
      'file': await MultipartFile.fromFile(apk.filePath, filename: apk.fileName),
    });
    final upResp = await dio.post<Map<String, dynamic>>(
      uploadUrl,
      data: form,
      options: Options(contentType: 'multipart/form-data'),
    );
    final fileUrl = (upResp.data?['data'] as Map?)?['url']?.toString() ??
        upResp.data?['url']?.toString();
    if (fileUrl == null) {
      return UploadResult.failed('上传失败: ${upResp.data}');
    }
    return UploadResult(ok: true, refId: fileUrl);
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    final params = await _commonParams();
    final resp = await dio.post<Map<String, dynamic>>(
      '$_domain/app/v1/update', // TODO(verify): 更新/提交审核端点与字段
      queryParameters: params,
      data: {
        'pkgName': packageName,
        'apkUrl': ?upload?.refId,
        'updateDesc': ?updateDesc,
        // OPPO: 提交审核由参数控制;仅上传时上层不调用本方法
      },
    );
    final errno = resp.data?['errno'];
    if (errno == 0) return SubmitResult(ok: true);
    return SubmitResult.failed('提交失败: ${resp.data}');
  }
}
