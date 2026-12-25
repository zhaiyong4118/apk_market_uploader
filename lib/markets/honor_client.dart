import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';

/// 荣耀开发者服务平台「应用市场-API传包服务」客户端。
///
/// 流程:API 密钥换账号级 Access Token -> 按包名查 appId -> 查询当前版本/审核状态。
/// 上传:get-file-upload-url(传 sha256 换 objectId)-> file-upload(multipart)
/// -> update-file-info 绑定 ->(可选)update-language-info 写新版本特性 -> submit-audit。
/// 文档:荣耀开发者服务平台《应用市场-API传包服务-API传包服务指引》。
class HonorClient extends MarketClient {
  HonorClient(super.credential, {required super.packageName, super.dio});

  static const _iamDomain = 'https://iam.developer.honor.com';
  static const _apiDomain =
      'https://appmarket-openapi-drcn.cloud.honor.com/openapi/v1/publish';

  /// 文件类型表中 APK 的取值。
  static const _fileTypeApk = 100;

  String get _clientId => credential.value('clientId') ?? '';
  String get _clientSecret => credential.value('clientSecret') ?? '';

  String? _token;
  int? _appId;

  Future<String> _getToken() async {
    final cached = _token;
    if (cached != null) return cached;
    final resp = await dio.post<Map<String, dynamic>>(
      '$_iamDomain/auth/token',
      data: {
        'grant_type': 'client_credentials',
        'client_id': _clientId,
        'client_secret': _clientSecret,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final token = resp.data?['access_token']?.toString();
    if (token == null || token.isEmpty) {
      throw Exception('获取荣耀 Access Token 失败: ${resp.data}');
    }
    return _token = token;
  }

  Future<Options> _authOptions() async => Options(
        headers: {'Authorization': 'Bearer ${await _getToken()}'},
      );

  /// 统一解析 `{code, msg, data}`;code != 0 视为业务失败。
  Map<String, dynamic> _unwrap(Response<dynamic> resp, String action) {
    final body = resp.data;
    if (body is! Map) {
      throw Exception('$action 响应格式异常: ${resp.data}');
    }
    final data = Map<String, dynamic>.from(body);
    final code = data['code'];
    if (code != 0) {
      throw Exception('$action 失败($code): ${data['msg'] ?? data}');
    }
    return data;
  }

  /// 按包名查该账号下的 APPID(创建应用时已绑定包名)。
  Future<int> _resolveAppId() async {
    final cached = _appId;
    if (cached != null) return cached;
    final resp = await dio.get<dynamic>(
      '$_apiDomain/get-app-id',
      queryParameters: {'pkgName': packageName},
      options: await _authOptions(),
    );
    final data = _unwrap(resp, '查询荣耀 APPID')['data'];
    if (data is List && data.isNotEmpty && data.first is Map) {
      final id = int.tryParse('${(data.first as Map)['appId']}');
      if (id != null) return _appId = id;
    }
    throw Exception(
      '荣耀账号下未找到包名 $packageName,请先在荣耀开发者服务平台创建应用并绑定包名',
    );
  }

  @override
  Future<ApkStatus> queryStatus() async {
    final appId = await _resolveAppId();
    final resp = await dio.get<dynamic>(
      '$_apiDomain/get-app-current-release',
      queryParameters: {'appId': appId},
      options: await _authOptions(),
    );
    final data = _unwrap(resp, '查询荣耀应用状态')['data'];
    if (data is! Map || data['auditResult'] == null) {
      return ApkStatus(
        market: type,
        ok: true,
        status: ReviewStatus.notFound,
      );
    }
    final map = Map<String, dynamic>.from(data);
    final extras = await _queryDetailExtras(appId);
    return ApkStatus(
      market: type,
      ok: true,
      versionName: map['versionName']?.toString(),
      versionCode: int.tryParse('${map['versionCode']}'),
      status: _mapAuditResult(map['auditResult']),
      auditOpinion: map['auditMessage']?.toString(),
      updatedAt: extras.releaseTime,
      updateDesc: (map['updateDesc'] ??
              map['newFeature'] ??
              map['releaseNote'] ??
              extras.newFeature)
          ?.toString(),
    );
  }

  /// 当前发布版本接口不返回时间与更新说明,由 get-app-detail 补充:
  /// publishInfo.releaseTime 为发布时间,languageInfo.newFeature 为版本特性。
  /// 失败不影响主状态查询。
  Future<({String? releaseTime, String? newFeature})> _queryDetailExtras(
    int appId,
  ) async {
    try {
      final resp = await dio.get<dynamic>(
        '$_apiDomain/get-app-detail',
        queryParameters: {'appId': appId},
        options: await _authOptions(),
      );
      final data = _unwrap(resp, '查询荣耀应用详情')['data'];
      if (data is! Map) return (releaseTime: null, newFeature: null);
      final publish = data['publishInfo'];
      final releaseTime = publish is Map
          ? '${publish['releaseTime'] ?? ''}'.trim()
          : '';
      var newFeature = '';
      final languages = data['languageInfo'];
      if (languages is List) {
        final items = languages.whereType<Map>().toList();
        final lang =
            items.where((e) => e['languageId'] == 'zh-CN').firstOrNull ??
                items.firstOrNull;
        newFeature = '${lang?['newFeature'] ?? ''}'.trim();
      }
      return (
        releaseTime: releaseTime.isEmpty ? null : releaseTime,
        newFeature: newFeature.isEmpty ? null : newFeature,
      );
    } catch (_) {
      return (releaseTime: null, newFeature: null);
    }
  }

  /// auditResult:0 审核中 / 1 审核通过 / 2 审核不通过 / 3 其他非审核状态 / 4 编辑中未提交。
  ReviewStatus _mapAuditResult(Object? value) {
    switch (int.tryParse('$value')) {
      case 0:
        return ReviewStatus.reviewing;
      case 1:
        return ReviewStatus.approved;
      case 2:
        return ReviewStatus.rejected;
      case 4:
        return ReviewStatus.draft;
      default:
        return ReviewStatus.unknown;
    }
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    try {
      final appId = await _resolveAppId();
      final sha256 = apk.sha256 ?? await sha256File(apk.filePath);

      // 1. 按文件信息申请上传路径,拿 objectId。
      final urlResp = await dio.post<dynamic>(
        '$_apiDomain/get-file-upload-url',
        queryParameters: {'appId': appId},
        options: await _authOptions(),
        data: [
          {
            'fileName': apk.fileName,
            'fileType': _fileTypeApk,
            'fileSize': apk.size,
            'fileSha256': sha256,
          }
        ],
      );
      final uploads = _unwrap(urlResp, '获取荣耀上传路径')['data'];
      if (uploads is! List || uploads.isEmpty || uploads.first is! Map) {
        return UploadResult.failed('荣耀未返回上传路径: $uploads');
      }
      final objectId = (uploads.first as Map)['objectId']?.toString() ?? '';
      if (objectId.isEmpty) {
        return UploadResult.failed('荣耀未返回 objectId: $uploads');
      }

      // 2. multipart 上传文件流(字段名 file)。
      final uploadResp = await dio.post<dynamic>(
        '$_apiDomain/file-upload',
        queryParameters: {'appId': appId, 'objectId': objectId},
        options: Options(
          headers: {'Authorization': 'Bearer ${await _getToken()}'},
          contentType: 'multipart/form-data',
        ),
        data: FormData.fromMap({
          'file': await MultipartFile.fromFile(
            apk.filePath,
            filename: apk.fileName,
            contentType: DioMediaType(
              'application',
              'vnd.android.package-archive',
            ),
          ),
        }),
      );
      _unwrap(uploadResp, '上传荣耀文件');

      // 3. 把文件绑定到应用。
      final bindResp = await dio.post<dynamic>(
        '$_apiDomain/update-file-info',
        queryParameters: {'appId': appId},
        options: await _authOptions(),
        data: {
          'bindingFileList': [
            {'objectId': int.tryParse(objectId) ?? objectId},
          ],
        },
      );
      _unwrap(bindResp, '绑定荣耀应用文件');

      return UploadResult(ok: true, refId: objectId);
    } on DioException catch (e) {
      return UploadResult.failed(_dioMessage(e));
    } catch (e) {
      return UploadResult.failed(_stripException(e));
    }
  }

  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    try {
      final appId = await _resolveAppId();
      final desc = updateDesc?.trim() ?? '';
      if (desc.isNotEmpty) {
        await _updateNewFeature(appId, desc);
      }
      final resp = await dio.post<dynamic>(
        '$_apiDomain/submit-audit',
        queryParameters: {'appId': appId},
        options: await _authOptions(),
        data: {'releaseType': 1},
      );
      _unwrap(resp, '提交荣耀审核');
      return const SubmitResult(ok: true);
    } on DioException catch (e) {
      return SubmitResult.failed(_dioMessage(e));
    } catch (e) {
      return SubmitResult.failed(_stripException(e));
    }
  }

  /// 写新版本特性:update-language-info 要求 appName/intro 必填,
  /// 因此先取回应用详情里的多语言信息,仅替换 zh-CN 的 newFeature 后局部更新。
  Future<void> _updateNewFeature(int appId, String newFeature) async {
    final detailResp = await dio.get<dynamic>(
      '$_apiDomain/get-app-detail',
      queryParameters: {'appId': appId},
      options: await _authOptions(),
    );
    final detail = _unwrap(detailResp, '查询荣耀应用详情')['data'];
    final languages = <Map<String, dynamic>>[];
    if (detail is Map && detail['languageInfo'] is List) {
      for (final item in detail['languageInfo'] as List) {
        if (item is Map) languages.add(Map<String, dynamic>.from(item));
      }
    }
    Map<String, dynamic>? target;
    for (final l in languages) {
      if (l['languageId'] == 'zh-CN') {
        target = l;
        break;
      }
    }
    target ??= languages.isNotEmpty ? languages.first : null;
    if (target == null) return;
    target['newFeature'] = newFeature;
    final resp = await dio.post<dynamic>(
      '$_apiDomain/update-language-info',
      queryParameters: {'appId': appId},
      options: await _authOptions(),
      data: {
        'languageInfoList': [target],
        'setAll': 0,
      },
    );
    _unwrap(resp, '更新荣耀版本特性');
  }

  String _dioMessage(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    if (data is Map) {
      final msg = data['msg'] ?? data['error_description'] ?? data['message'];
      if (msg != null) return 'HTTP ${status ?? '-'}: $msg';
    }
    final parts = <String>[
      'HTTP ${status ?? '-'}',
      e.message ?? e.type.name,
      if (data != null) '$data',
    ];
    return parts.join(' | ');
  }

  String _stripException(Object e) =>
      e.toString().replaceFirst('Exception: ', '');
}
