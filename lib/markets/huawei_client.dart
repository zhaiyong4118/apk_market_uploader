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
    final data = resp.data ?? const {};
    return ApkStatus(
      market: type,
      ok: true,
      versionName: (data['versionNumber'] ?? data['versionId'])?.toString(),
      status: _mapState(data['releaseState'] ?? data['auditResult']),
      updatedAt: data['updatedTime']?.toString(),
      auditOpinion: data['auditOpinion']?.toString(),
    );
  }

  ReviewStatus _mapState(Object? state) {
    final s = state?.toString() ?? '';
    if (s.contains('审核通过') || s.contains('pass')) return ReviewStatus.approved;
    if (s.contains('驳回') || s.contains('reject')) return ReviewStatus.rejected;
    if (s.contains('审核中') || s == '1') return ReviewStatus.reviewing;
    return ReviewStatus.unknown;
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    final sha256 = apk.sha256 ?? await sha256File(apk.filePath);
    // 1. 获取上传地址
    final urlResp = await dio.get<Map<String, dynamic>>(
      '$_domain/publish/v2/upload-url/for-obs',
      queryParameters: {
        'appId': _appId,
        'fileName': apk.fileName,
        'contentLength': apk.size,
        'sha256': sha256,
        'releaseType': 1,
      },
      options: Options(headers: await _headers()),
    );
    final data = urlResp.data ?? const {};
    final uploadUrl = data['returnUrl']?.toString();
    final objectId = data['objectId']?.toString();
    final header = (data['header'] as Map?)?.cast<String, dynamic>() ?? {};
    if (uploadUrl == null || objectId == null) {
      return UploadResult.failed('获取上传地址失败: $data');
    }
    // 2. PUT 上传(原样带回返回的 header)
    await dio.put<void>(
      uploadUrl,
      data: File(apk.filePath).openRead(),
      options: Options(
        headers: {...header, 'Content-Type': 'application/octet-stream'},
      ),
    );
    // 3. 绑定软件包(fileType=5)
    await dio.post<Map<String, dynamic>>(
      '$_domain/publish/v2/app-file-info',
      queryParameters: {'appId': _appId},
      options: Options(headers: await _headers()),
      data: {
        'lang': 'zh-CN',
        'fileType': 5,
        'files': [
          {
            'fileName': apk.fileName,
            'size': apk.size,
            'obfuscated': false,
            'objectId': objectId,
          },
        ],
      },
    );
    return UploadResult(ok: true, refId: objectId);
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    // 更新语言描述(更新说明)
    if (updateDesc != null && updateDesc.trim().isNotEmpty) {
      await dio.post<Map<String, dynamic>>(
        '$_domain/publish/v2/app-language-info',
        queryParameters: {'appId': _appId},
        options: Options(headers: await _headers()),
        data: {
          'defaultLanguage': 'zh-CN',
          'languages': [
            {'lang': 'zh-CN', 'description': updateDesc},
          ],
        },
      );
    }
    final resp = await dio.post<Map<String, dynamic>>(
      '$_domain/publish/v2/app-submit',
      queryParameters: {'appid': _appId},
      options: Options(headers: await _headers()),
    );
    final code = (resp.data?['ret'] as Map?)?['code'] ?? resp.data?['code'];
    if (code == 0 || code == null) return SubmitResult(ok: true);
    return SubmitResult.failed('提交失败: ${resp.data}');
  }
}
