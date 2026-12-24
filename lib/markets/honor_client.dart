import 'dart:io';

import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';

/// 荣耀开发者服务平台 API 客户端。
///
/// 流程与华为相近:client_id/secret 换 token → 计算 sha256 获取上传地址 →
/// multipart/PUT 上传 → 更新文件信息 → 提交审核。
/// 注意:荣耀接口路径以官方最新文档为准,如返回异常需核对 `_domain` 与端点。
class HonorClient extends MarketClient {
  HonorClient(super.credential, {required super.packageName, super.dio});

  // TODO(verify): 确认荣耀正式环境接口域名与路径。
  static const _domain = 'https://developer.honor.com/api';

  String get _clientId => credential.value('clientId') ?? '';
  String get _clientSecret => credential.value('clientSecret') ?? '';
  String get _appId => credential.value('appId') ?? '';

  String? _token;

  Future<String> _getToken() async {
    final cached = _token;
    if (cached != null) return cached;
    final resp = await dio.post<Map<String, dynamic>>(
      '$_domain/oauth2/v1/token',
      data: {
        'client_id': _clientId,
        'client_secret': _clientSecret,
        'grant_type': 'client_credentials',
      },
    );
    final token = resp.data?['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw Exception('获取荣耀 token 失败: ${resp.data}');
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
    final resp = await dio.get<Map<String, dynamic>>(
      '$_domain/publish/v2/app-info',
      queryParameters: {'appId': _appId, 'lang': 'zh-CN'},
      options: Options(headers: await _headers()),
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
    await dio.put<void>(
      uploadUrl,
      data: File(apk.filePath).openRead(),
      options: Options(headers: {...header, 'Content-Type': 'application/octet-stream'}),
    );
    await dio.post<Map<String, dynamic>>(
      '$_domain/publish/v2/app-file-info',
      queryParameters: {'appId': _appId},
      options: Options(headers: await _headers()),
      data: {
        'lang': 'zh-CN',
        'fileType': 5,
        'files': [
          {'fileName': apk.fileName, 'size': apk.size, 'objectId': objectId},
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
