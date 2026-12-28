import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import 'hash_util.dart';
import 'market_client.dart';
import 'signing/xiaomi_signer.dart';

/// 小米应用商店自动发布接口客户端。
///
/// 域名:https://api.developer.xiaomi.com/devupload。
/// 特点:`/dev/push` 调用即进入更新流程 → 不支持"只上传不提审"。
/// `/dev/query` 可查应用包信息(仅返回线上最新版本，不返回审核中的版本，
/// 官方 FAQ 明确未开放审核状态查询)。
class XiaomiClient extends MarketClient {
  XiaomiClient(super.credential, {required super.packageName, super.dio});

  static const _pushUrl = 'https://api.developer.xiaomi.com/devupload/dev/push';
  static const _queryUrl =
      'https://api.developer.xiaomi.com/devupload/dev/query';
  static const _signer = XiaomiSigner();

  String get _userName => credential.value('userName') ?? '';
  String get _publicKey => credential.value('publicKey') ?? '';
  String get _privateKey => credential.value('privateKey') ?? '';

  @override
  Future<ApkStatus> queryStatus() async {
    try {
      final requestData = jsonEncode({
        'userName': _userName,
        'packageName': packageName,
      });
      final sig = _signer.buildSig(
        paramMd5: {'RequestData': XiaomiSigner.md5OfString(requestData)},
        accessPassword: _privateKey,
        publicKeyPem: _publicKey,
      );
      final resp = await dio.post<Map<String, dynamic>>(
        _queryUrl,
        data: FormData.fromMap({'RequestData': requestData, 'SIG': sig}),
      );
      final body = resp.data;
      final result = body?['result'];
      if (result != 0) {
        final msg = body?['message']?.toString() ?? '';
        return ApkStatus.failed(
          type,
          msg.isEmpty ? '小米查询失败: $body' : '小米查询失败($result): $msg',
        );
      }
      final info = body?['packageInfo'];
      final map = info is Map ? info : const {};
      final rawCode = map['versionCode'];
      final versionCode = rawCode is num
          ? rawCode.toInt()
          : int.tryParse('${rawCode ?? ''}');
      final exists = info is Map && map.isNotEmpty;
      // /dev/query 只返回线上版本，不返回审核中版本；updateVersion=false 时表示版本更新
      // 正在审核/处理中（审核期间不允许再次更新版本），据此映射为审核中。
      final updateVersion = body?['updateVersion'];
      final reviewing = exists && (updateVersion == false || updateVersion?.toString().toLowerCase() == 'false');
      return ApkStatus(
        market: type,
        ok: true,
        versionName: map['versionName']?.toString(),
        versionCode: versionCode,
        status: !exists
            ? ReviewStatus.notFound
            : reviewing
                ? ReviewStatus.reviewing
                : ReviewStatus.published,
      );
    } catch (e) {
      return ApkStatus.failed(type, '$e'.replaceFirst('Exception: ', ''));
    }
  }

  @override
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc}) async {
    final appInfo = {
      'appName': packageName,
      'packageName': packageName,
      if (apk.versionName != null) 'versionName': apk.versionName,
      if (updateDesc != null && updateDesc.trim().isNotEmpty)
        'desc': updateDesc,
    };
    // synchroType: 0=新增 1=更新包 2=内容更新。工具面向已存在应用,取 1。
    final requestData = {
      'userName': _userName,
      'appInfo': appInfo,
      'synchroType': 1,
    };
    final requestDataStr = jsonEncode(requestData);

    final apkMd5 = apk.md5 ?? await md5File(apk.filePath);
    final paramMd5 = {
      'RequestData': XiaomiSigner.md5OfString(requestDataStr),
      'apk': apkMd5,
    };
    final sig = _signer.buildSig(
      paramMd5: paramMd5,
      accessPassword: _privateKey,
      publicKeyPem: _publicKey,
    );

    final form = FormData.fromMap({
      'RequestData': requestDataStr,
      'SIG': sig,
      'apk': await MultipartFile.fromFile(apk.filePath, filename: apk.fileName),
    });
    final resp = await dio.post<Map<String, dynamic>>(_pushUrl, data: form);
    final data = resp.data ?? const {};
    final result = data['result']?.toString() ?? '';
    // 官方文档:/dev/push 成功返回 result=0,非 0 为失败(部分旧实现返回 SUCC)。
    if (result == '0' || result.toUpperCase() == 'SUCC') {
      return UploadResult(ok: true, refId: result.isEmpty ? 'SUCC' : result);
    }
    final message = data['message']?.toString() ?? '';
    if (message.isNotEmpty) {
      return UploadResult.failed(
        '小米推送失败${result.isEmpty ? '' : '($result)'}: $message',
      );
    }
    return UploadResult.failed('小米推送失败: $data');
  }

  /// push 已完成提交,无需二次提审。
  @override
  Future<SubmitResult> submitReview({
    String? updateDesc,
    UploadResult? upload,
  }) async {
    return SubmitResult(ok: true);
  }
}
