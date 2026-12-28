import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';

/// 华为 AppGallery Connect Publishing API 客户端。
///
/// 鉴权:client_id + client_secret 换 access_token(client_credentials)。
/// 域名:https://connect-api.cloud.huawei.com/api
class HuaweiClient extends MarketClient {
  HuaweiClient(super.credential, {required super.packageName, super.dio});

  static const _domain = 'https://connect-api.cloud.huawei.com/api';

  String get _clientId => credential.value('clientId') ?? '';
  String get _clientSecret => credential.value('clientSecret') ?? '';
  String get _appId => credential.value('appId') ?? '';

  String? _token;

  /// 403 时给出可操作的排查提示。
  Future<T> _with403Hint<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        throw Exception(
          '华为接口返回 403 无权限：请确认使用的是「开发者级凭证」创建的 API 客户端（项目保持 N/A、角色含管理员/APP管理员），Client ID 为凭证ID/客户端ID。',
        );
      }
      rethrow;
    }
  }

  Future<String> _getToken() async {
    final cached = _token;
    if (cached != null) return cached;
    final resp = await _with403Hint(
      () => dio.post<Map<String, dynamic>>(
        '$_domain/oauth2/v1/token',
        data: {
          'client_id': _clientId,
          'client_secret': _clientSecret,
          'grant_type': 'client_credentials',
        },
      ),
    );
    final token = resp.data?['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw Exception('获取华为 token 失败: ${resp.data}');
    }
    return _token = token;
  }

  Future<Map<String, dynamic>> _headers() async => {
        'Authorization': 'Bearer ${await _getToken()}',
        'client_id': _clientId,
        'Content-Type': 'application/json',
      };

  /// 解析响应中的 ret(文档声明为 JSON 字符串,实际也可能直接是对象)。
  Map<String, dynamic> _ret(Map<String, dynamic>? body) {
    final raw = body?['ret'];
    if (raw is Map) return raw.cast<String, dynamic>();
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return decoded.cast<String, dynamic>();
      } catch (_) {}
    }
    return const {};
  }

  /// 读取业务返回码(兼容数字/字符串)。
  String? _retCode(Map<String, dynamic>? body) {
    final code = _ret(body)['code'] ?? body?['code'];
    return code?.toString();
  }

  @override
  Future<ApkStatus> queryStatus() async {
    final headers = await _headers();
    final resp = await _with403Hint(
      () => dio.get<Map<String, dynamic>>(
        '$_domain/publish/v2/app-info',
        queryParameters: {'appId': _appId, 'lang': 'zh-CN'},
        options: Options(headers: headers),
      ),
    );
    final body = resp.data ?? const {};
    final ret = body['ret'];
    if (ret is Map && ret['code'] != 0) {
      throw Exception(
        '查询华为应用信息失败(${ret['code']}): ${ret['msg'] ?? ''}',
      );
    }
    final audit = (body['auditInfo'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final info = (body['appInfo'] as Map?)?.cast<String, dynamic>() ?? body;
    final languages = body['languages'];
    String? updateDesc;
    if (languages is List) {
      final items = languages.whereType<Map>().toList();
      final lang = items.where((e) => e['lang'] == 'zh-CN').firstOrNull ??
          items.firstOrNull;
      final features = lang?['newFeatures']?.toString().trim() ?? '';
      if (features.isNotEmpty) updateDesc = features;
    }
    return ApkStatus(
      market: type,
      ok: true,
      versionName:
          (info['versionNumber'] ?? info['onShelfVersionNumber'])?.toString(),
      versionCode: int.tryParse('${info['versionCode']}'),
      status: _mapState(info['releaseState']),
      updatedAt: (info['updateTime'] ?? info['releaseTime'])?.toString(),
      auditOpinion: audit['auditOpinion']?.toString(),
      updateDesc: updateDesc,
    );
  }

  /// releaseState(releaseType=1):0 已上架 / 1 上架审核不通过 / 2 已下架 /
  /// 3 待上架 / 4 审核中 / 5 升级审核中 / 6 申请下架 / 7 草稿 /
  /// 8 升级审核不通过 / 9 下架审核不通过 / 10 开发者下架 / 11 撤销上架 /
  /// 12 预审中 / 13 预审不通过。
  ReviewStatus _mapState(Object? state) {
    switch (int.tryParse('$state')) {
      case 0:
      case 6:
      case 11:
        return ReviewStatus.published;
      case 1:
      case 8:
      case 9:
      case 13:
        return ReviewStatus.rejected;
      case 3:
        return ReviewStatus.approved;
      case 4:
      case 5:
      case 12:
        return ReviewStatus.reviewing;
      case 7:
        return ReviewStatus.draft;
      case 2:
      case 10:
        return ReviewStatus.notFound;
      default:
        return ReviewStatus.unknown;
    }
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    final sha256 = apk.sha256 ?? await sha256File(apk.filePath);
    // 1. 获取上传地址(实际响应结构为 urlInfo: {url, objectId, method, headers})
    final headers = await _headers();
    final urlResp = await _with403Hint(
      () => dio.get<Map<String, dynamic>>(
        '$_domain/publish/v2/upload-url/for-obs',
        queryParameters: {
          'appId': _appId,
          'fileName': apk.fileName,
          'contentLength': apk.size,
          'sha256': sha256,
          'releaseType': 1,
        },
        options: Options(headers: headers),
      ),
    );
    final data = urlResp.data ?? const {};
    final ret = data['ret'];
    if (ret is Map && ret['code'] != 0) {
      return UploadResult.failed(
        '获取上传地址失败(${ret['code']}): ${ret['msg'] ?? ''}',
      );
    }
    final urlInfo = (data['urlInfo'] as Map?)?.cast<String, dynamic>() ?? const {};
    final uploadUrl = urlInfo['url']?.toString();
    final objectId = urlInfo['objectId']?.toString();
    final rawHeaders = urlInfo['headers'];
    final header = rawHeaders is Map
        ? rawHeaders.map((k, v) => MapEntry('$k', '$v'))
        : const <String, String>{};
    if (uploadUrl == null || uploadUrl.isEmpty || objectId == null || objectId.isEmpty) {
      return UploadResult.failed('获取上传地址失败: $data');
    }
    // 2. PUT 上传(携带返回的 headers;Content-Length 参与签名,流式上传需显式指定)
    final putHeaders = <String, dynamic>{
      for (final e in header.entries)
        if (e.key.toLowerCase() != 'host' && e.key.toLowerCase() != 'content-length')
          e.key: e.value,
      Headers.contentLengthHeader: '${apk.size}',
      Headers.contentTypeHeader: 'application/octet-stream',
    };
    await dio.put<void>(
      uploadUrl,
      data: File(apk.filePath).openRead(),
      options: Options(headers: putHeaders),
    );
    // 3. 更新应用文件信息:绑定软件包(fileType=5, PUT, fileDestUrl 填 objectId)
    final bindHeaders = await _headers();
    final bindResp = await _with403Hint(
      () => dio.put<Map<String, dynamic>>(
        '$_domain/publish/v2/app-file-info',
        queryParameters: {'appId': _appId, 'releaseType': 1},
        options: Options(headers: bindHeaders),
        data: {
          'fileType': 5,
          'files': [
            {'fileName': apk.fileName, 'fileDestUrl': objectId},
          ],
        },
      ),
    );
    final bindCode = _retCode(bindResp.data);
    if (bindCode != null && bindCode != '0') {
      final msg = _ret(bindResp.data)['msg'] ?? '';
      return UploadResult.failed('绑定软件包失败($bindCode): $msg');
    }
    return UploadResult(ok: true, refId: objectId);
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    // 更新应用语言信息(PUT 单语言对象,newFeatures 为新版本简介)
    if (updateDesc != null && updateDesc.trim().isNotEmpty) {
      final langHeaders = await _headers();
      final langResp = await _with403Hint(
        () => dio.put<Map<String, dynamic>>(
          '$_domain/publish/v2/app-language-info',
          queryParameters: {'appId': _appId, 'releaseType': 1},
          options: Options(headers: langHeaders),
          data: {'lang': 'zh-CN', 'newFeatures': updateDesc.trim()},
        ),
      );
      final langCode = _retCode(langResp.data);
      if (langCode != null && langCode != '0') {
        final msg = _ret(langResp.data)['msg'] ?? '';
        return SubmitResult.failed('更新版本说明失败($langCode): $msg');
      }
    }
    // 提交发布:传包后华为需异步解析/安全检测,204144735 表示仍在检测中,稍后重试
    const maxAttempts = 9;
    final submitHeaders = await _headers();
    for (var attempt = 1;; attempt++) {
      final resp = await _with403Hint(
        () => dio.post<Map<String, dynamic>>(
          '$_domain/publish/v2/app-submit',
          queryParameters: {'appid': _appId},
          options: Options(headers: submitHeaders),
        ),
      );
      final code = _retCode(resp.data);
      if (code == null || code == '0') return SubmitResult(ok: true);
      if (code == '204144735' && attempt < maxAttempts) {
        await Future<void>.delayed(const Duration(seconds: 15));
        continue;
      }
      final msg = _ret(resp.data)['msg'] ?? '';
      final hint = code == '204144735' ? '(文件安全检测中,请稍后重试)' : '';
      return SubmitResult.failed('提交失败$hint($code): $msg');
    }
  }
}
