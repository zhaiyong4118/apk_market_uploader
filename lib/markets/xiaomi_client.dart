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
/// 特点:`/dev/push` 调用即进入更新流程 → 不支持"只上传不提审";且未开放
/// 审核状态查询接口 → 不支持状态查询。二者由 [supportsUploadOnly] /
/// [supportsStatusQuery]=false 表达,上层据此禁用相应操作。
class XiaomiClient extends MarketClient {
  XiaomiClient(super.credential, {required super.packageName, super.dio});

  static const _pushUrl = 'https://api.developer.xiaomi.com/devupload/dev/push';
  static const _signer = XiaomiSigner();

  String get _userName => credential.value('userName') ?? '';
  String get _publicKey => credential.value('publicKey') ?? '';
  String get _privateKey => credential.value('privateKey') ?? '';

  @override
  Future<ApkStatus> queryStatus() async => ApkStatus.notSupported(type);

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
    final result = resp.data?['result']?.toString() ?? '';
    if (result.toUpperCase() == 'SUCC') {
      return UploadResult(ok: true, refId: result);
    }
    return UploadResult.failed('小米推送失败: ${resp.data}');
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
