import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/apk_info.dart';
import '../models/apk_status.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import '../services/app_logger.dart';

/// 上传(传包)结果;[refId] 为后续提审所需的引用(如流水号/objectId)。
class UploadResult {
  const UploadResult({
    required this.ok,
    this.refId,
    this.extra,
    this.error,
  });
  final bool ok;

  /// 主引用:objectId / 流水号 / fileUrl 等。
  final String? refId;

  /// 提审可能需要的附加数据(如 md5、versionCode)。
  final Map<String, String>? extra;
  final String? error;

  factory UploadResult.failed(String error) =>
      UploadResult(ok: false, error: error);
}

/// 提交审核结果。
class SubmitResult {
  const SubmitResult({required this.ok, this.error});
  final bool ok;
  final String? error;

  factory SubmitResult.failed(String error) =>
      SubmitResult(ok: false, error: error);
}

/// 各市场客户端统一接口。
///
/// 实现按官方文档的鉴权与流程,差异由 [supportsStatusQuery] /
/// [supportsUploadOnly] 暴露给上层 UI 与编排器。
abstract class MarketClient {
  MarketClient(this.credential, {required this.packageName, Dio? dio})
      : dio = dio ?? _createDio();

  static Dio _createDio() {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 120),
      responseType: ResponseType.json,
    ));
    // 请求/响应 JSON 写入日志文件（敏感字段脱敏），便于排查各市场接口。
    // 测试环境无默认 dio 路径，跳过挂载避免污染测试。
    if (!const bool.fromEnvironment('FLUTTER_TEST')) {
      dio.interceptors.add(_logInterceptor());
    }
    return dio;
  }

  final MarketCredential credential;
  final Dio dio;

  MarketType get type => credential.type;
  MarketInfo get info => credential.info;

  /// 应用真实包名(用于跳转后台定位)。
  final String packageName;

  bool get supportsStatusQuery => info.supportsStatusQuery;
  bool get supportsUploadOnly => info.supportsUploadOnly;

  /// e: 跳转后台。
  String buildWebConsoleUrl() => info.consoleUrlBuilder(packageName);

  /// b: 查询最新状态(不支持的市场应返回 [ApkStatus.notSupported])。
  Future<ApkStatus> queryStatus();

  /// c/d: 上传 APK。[apk] 已包含本地路径;摘要由客户端按需计算。
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc});

  /// c: 提交审核;[upload] 为上一步上传结果(部分市场需要引用)。
  Future<SubmitResult> submitReview({String? updateDesc, UploadResult? upload});
}

const _maxLogLength = 8000;

Interceptor _logInterceptor() => InterceptorsWrapper(
      onRequest: (options, handler) {
        final uri = options.uri;
        _log('[net] --> ${options.method} ${uri.host}${uri.path}');
        if (uri.queryParameters.isNotEmpty) {
          _log('[net]     query: ${_safeLog(uri.queryParameters)}');
        }
        final data = options.data;
        if (data is FormData) {
          final fields = {for (final e in data.fields) e.key: e.value};
          _log(
              '[net]     form: ${_safeLog(fields)} files=${data.files.map((f) => f.key).toList()}');
        } else if (data != null) {
          _log('[net]     body: ${_safeLog(data)}');
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        final req = response.requestOptions;
        _log(
            '[net] <-- ${response.statusCode} ${req.uri.host}${req.uri.path} ${_safeLog(response.data)}');
        handler.next(response);
      },
      onError: (e, handler) {
        final req = e.requestOptions;
        _log(
            '[net] <!! ${e.response?.statusCode ?? ''} ${req.uri.host}${req.uri.path} ${e.message} ${_safeLog(e.response?.data)}');
        handler.next(e);
      },
    );

/// 同时输出到控制台与本地日志文件。
void _log(String message) {
  debugPrint(message);
  AppLogger.instance.log('net', message);
}

/// 脱敏后序列化为单行 JSON;过长时截断。
String _safeLog(Object? data) {
  final source = data is String ? _tryDecodeJson(data) : data;
  String out;
  try {
    out = jsonEncode(_maskValue(source));
  } catch (_) {
    out = '$source';
  }
  if (out.length > _maxLogLength) {
    out = '${out.substring(0, _maxLogLength)}…(共${out.length}字符)';
  }
  return out;
}

Object? _tryDecodeJson(String text) {
  try {
    return jsonDecode(text);
  } catch (_) {
    return text;
  }
}

Object? _maskValue(Object? value) {
  if (value is Map) {
    return {
      for (final e in value.entries)
        '${e.key}': _isSensitiveKey('${e.key}')
            ? '***'
            : _maskValue(e.value),
    };
  }
  if (value is List) return value.map(_maskValue).toList();
  if (value is String) {
    return value
        .replaceAllMapped(RegExp(r'1[3-9]\d{9}'), (_) => '1**********')
        .replaceAllMapped(
            RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'), (_) => '***@***');
  }
  return value;
}

bool _isSensitiveKey(String key) {
  final k = key.toLowerCase();
  return k.contains('secret') ||
      k.contains('password') ||
      k.contains('privatekey') ||
      k.contains('token') ||
      k.contains('mobile') ||
      k.contains('phone') ||
      k.contains('email') ||
      k.contains('username') ||
      k == 'sign' ||
      k == 'sig' ||
      k == 'signature' ||
      k == 'test_desc' ||
      k == 'remark';
}
