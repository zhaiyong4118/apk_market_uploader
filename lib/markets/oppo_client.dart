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
  static final _acceptAll = Options(validateStatus: (_) => true);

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

  /// 公共参数 + 业务参数签名。
  ///
  /// 文档:除 api_sign 外的全部参数(公共+业务)按 ASCII 升序拼 `k=v&...`,
  /// 值为 null 不参与,再以 client_secret 为 key 做 HMAC-SHA256 取小写十六进制。
  Map<String, String> _signed(Map<String, dynamic> biz, String token) {
    final all = <String, String>{
      for (final e in biz.entries)
        if (e.value != null) e.key: '${e.value}',
      'access_token': token,
      'timestamp': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
    };
    final keys = all.keys.toList()..sort();
    final joined = keys.map((k) => '$k=${all[k]}').join('&');
    final sign = Hmac(sha256, utf8.encode(_clientSecret))
        .convert(utf8.encode(joined))
        .toString();
    return {...all, 'api_sign': sign};
  }

  Future<Map<String, String>> _signedQuery([
    Map<String, dynamic> biz = const {},
  ]) async {
    final token = await _getToken();
    return _signed(biz, token);
  }

  /// errno 非 0 / HTTP 非 2xx 时返回错误信息,成功返回 null。
  String? _errOf(Response<Map<String, dynamic>> resp) {
    final body = resp.data;
    if (body != null) {
      final errno = body['errno'];
      if (errno == 0) return null;
      final data = body['data'];
      if (data is Map && data['message'] != null) return '${data['message']}';
      if (body['message'] != null) return '${body['message']}';
      return '$body';
    }
    final code = resp.statusCode;
    if (code != null && (code < 200 || code >= 300)) return 'HTTP $code';
    return null;
  }

  String? _nonEmpty(Object? v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  Future<Map<String, dynamic>> _fetchAppInfo() async {
    final resp = await dio.get<Map<String, dynamic>>(
      '$_domain/resource/v1/app/info',
      queryParameters: await _signedQuery({'pkg_name': packageName}),
      options: _acceptAll,
    );
    final err = _errOf(resp);
    if (err != null) throw Exception('获取 OPPO 应用信息失败: $err');
    final data = resp.data?['data'];
    if (data is! Map) throw Exception('获取 OPPO 应用信息失败: ${resp.data}');
    return Map<String, dynamic>.from(data);
  }

  @override
  Future<ApkStatus> queryStatus() async {
    try {
      final info = await _fetchAppInfo();
      final audit = _nonEmpty(info['audit_status']) ?? '';
      final auditName = _nonEmpty(info['audit_status_name']) ?? '';
      final state = _nonEmpty(info['state']) ?? '';
      final status = _mapState(audit, auditName, state);
      final opinion = _nonEmpty(info['refuse_advice']) ??
          _nonEmpty(info['refuse_reason']) ??
          (status == ReviewStatus.rejected ? _nonEmpty(auditName) : null);
      return ApkStatus(
        market: type,
        ok: true,
        versionName: _nonEmpty(info['version_name']),
        versionCode: int.tryParse(_nonEmpty(info['version_code']) ?? ''),
        status: status,
        updatedAt: _nonEmpty(info['update_time']),
        auditOpinion: opinion,
        updateDesc: _nonEmpty(info['update_desc']),
      );
    } catch (e) {
      return ApkStatus.failed(type, '$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// 审核状态对照表(文档 10834)+ audit_status_name 兜底。
  ReviewStatus _mapState(String audit, String auditName, String state) {
    switch (audit) {
      case '1':
      case '4':
      case '00':
        return ReviewStatus.reviewing;
      case '2':
      case '6':
      case '7':
      case '11':
        return ReviewStatus.approved;
      case '111':
        return ReviewStatus.published;
      case '3':
      case '5':
      case '-11':
      case '22':
      case '444':
        return ReviewStatus.rejected;
      case '0':
        return ReviewStatus.draft;
      case '222':
        return ReviewStatus.notFound;
    }
    if (auditName.contains('审核中')) return ReviewStatus.reviewing;
    if (auditName.contains('不通过') ||
        auditName.contains('打回') ||
        auditName.contains('驳回')) {
      return ReviewStatus.rejected;
    }
    if (auditName.contains('通过')) return ReviewStatus.approved;
    if (auditName.contains('上线')) return ReviewStatus.published;
    if (state == '1') return ReviewStatus.published;
    if (state == '2') return ReviewStatus.notFound;
    return ReviewStatus.unknown;
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    // 1. 获取上传地址 + 一次性 sign
    final cfgResp = await dio.get<Map<String, dynamic>>(
      '$_domain/resource/v1/upload/get-upload-url',
      queryParameters: await _signedQuery(),
      options: _acceptAll,
    );
    final cfgErr = _errOf(cfgResp);
    if (cfgErr != null) return UploadResult.failed('获取上传配置失败: $cfgErr');
    final cfg = cfgResp.data?['data'];
    final uploadUrl = cfg is Map ? _nonEmpty(cfg['upload_url']) : null;
    final oneTimeSign = cfg is Map ? _nonEmpty(cfg['sign']) : null;
    if (uploadUrl == null || oneTimeSign == null) {
      return UploadResult.failed('获取上传配置失败: ${cfgResp.data}');
    }
    // 2. multipart 上传:type=apk + 一次性 sign + file
    final form = FormData.fromMap({
      'type': 'apk',
      'sign': oneTimeSign,
      'file': await MultipartFile.fromFile(apk.filePath, filename: apk.fileName),
    });
    final upResp = await dio.post<Map<String, dynamic>>(
      uploadUrl,
      data: form,
      options: Options(
        contentType: 'multipart/form-data',
        validateStatus: (_) => true,
      ),
    );
    final upErr = _errOf(upResp);
    if (upErr != null) return UploadResult.failed('上传失败: $upErr');
    final upData = upResp.data?['data'];
    final fileUrl = upData is Map ? _nonEmpty(upData['url']) : null;
    if (fileUrl == null) return UploadResult.failed('上传失败: ${upResp.data}');
    return UploadResult(
      ok: true,
      refId: fileUrl,
      extra: {
        if (_nonEmpty(apk.md5) != null) 'md5': apk.md5!.trim(),
        if (upData is Map && _nonEmpty(upData['md5']) != null)
          'md5': '${upData['md5']}'.trim(),
        if (apk.versionCode != null) 'versionCode': '${apk.versionCode}',
        if (_nonEmpty(apk.versionName) != null)
          'versionName': apk.versionName!.trim(),
      },
    );
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    final fileUrl = _nonEmpty(upload?.refId);
    if (fileUrl == null) return SubmitResult.failed('缺少 APK 上传地址，请重新上传');
    try {
      // 发布接口要求完整资料,先读取线上已有资料再替换包地址/版本/更新说明。
      final info = await _fetchAppInfo();
      final extra = upload?.extra ?? const <String, String>{};
      final versionCode = _nonEmpty(extra['versionCode']) ??
          _nonEmpty(info['version_code']);
      if (versionCode == null) {
        return SubmitResult.failed('缺少版本号，无法提交 OPPO 审核');
      }
      final md5 = _nonEmpty(extra['md5']) ?? _nonEmpty(info['apk_md5']);
      final desc = _nonEmpty(updateDesc) ??
          _nonEmpty(info['update_desc']) ??
          '问题修复与优化';

      final params = <String, dynamic>{
        'pkg_name': packageName,
        'version_code': versionCode,
        'apk_url': jsonEncode([
          {
            'url': fileUrl,
            'md5': ?md5,
            'cpu_code': 0,
          }
        ]),
        'online_type': 1,
        'update_desc': desc,
        'test_desc': _nonEmpty(info['test_desc']) ?? '无',
      };
      const copyKeys = [
        'app_name',
        'second_category_id',
        'third_category_id',
        'summary',
        'detail_desc',
        'privacy_source_url',
        'icon_url',
        'pic_url',
        'landscape_pic_url',
        'video_url',
        'copyright_url',
        'icp_url',
        'age_level',
        'adaptive_equipment',
        'adaptive_type',
        'business_username',
        'business_email',
        'business_mobile',
        'game_type',
        'ascription_type',
        'authorize_type',
        'authorize_url',
        'authorize_desc',
        'approval_doc_number',
        'approval_doc_type',
        'approval_doc_start_time',
        'approval_doc_end_time',
        'approval_doc_url',
        'record_identification_code',
        'record_identification_image',
        'culture_record_number',
        'culture_record_url',
        'operation_license_url',
        'absolve_declare_url',
      ];
      for (final k in copyKeys) {
        final v = _nonEmpty(info[k]);
        if (v != null) params[k] = v;
      }

      final token = await _getToken();
      final resp = await dio.post<Map<String, dynamic>>(
        '$_domain/resource/v1/app/upd',
        data: _signed(params, token),
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (_) => true,
        ),
      );
      final err = _errOf(resp);
      if (err != null) return SubmitResult.failed('提交失败: $err');
      return const SubmitResult(ok: true);
    } catch (e) {
      return SubmitResult.failed('$e'.replaceFirst('Exception: ', ''));
    }
  }
}
