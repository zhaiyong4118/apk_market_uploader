import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/huawei_client.dart';
import 'package:apk_market_uploader/models/apk_info.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.appInfoBody);

  final Map<String, dynamic> appInfoBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = options.path.contains('/oauth2/v1/token')
        ? {'access_token': 'token', 'expires_in': 3600}
        : appInfoBody;
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

HuaweiClient _client(Map<String, dynamic> appInfoBody) {
  final credential = MarketCredential(type: MarketType.huawei, fields: {
    'clientId': 'cid',
    'clientSecret': 'secret',
    'appId': '123',
  });
  return HuaweiClient(
    credential,
    packageName: 'com.example.app',
    dio: Dio()..httpClientAdapter = _FakeAdapter(appInfoBody),
  );
}

void main() {
  test('华为查询解析 appInfo 嵌套结构并映射 releaseState', () async {
    final status = await _client({
      'ret': {'code': 0, 'msg': 'success'},
      'appInfo': {
        'releaseState': 4,
        'versionNumber': '2.1.0',
        'versionCode': 210,
        'updateTime': '2026-12-24 10:00:00',
      },
      'auditInfo': {'auditOpinion': '请补充截图'},
      'languages': [
        {'lang': 'zh-CN', 'newFeatures': '修复已知问题，提升体验'},
      ],
    }).queryStatus();

    expect(status.ok, isTrue);
    expect(status.status, ReviewStatus.reviewing);
    expect(status.versionName, '2.1.0');
    expect(status.versionCode, 210);
    expect(status.auditOpinion, '请补充截图');
    expect(status.updateDesc, '修复已知问题，提升体验');
  });

  test('华为已上架状态映射为已上架', () async {
    final status = await _client({
      'ret': {'code': 0, 'msg': 'success'},
      'appInfo': {'releaseState': 0, 'versionNumber': '1.0.0'},
    }).queryStatus();

    expect(status.status, ReviewStatus.published);
  });

  test('华为业务错误码抛出明确信息', () async {
    expect(
      () => _client({
        'ret': {'code': 204144654, 'msg': 'app not exist'},
      }).queryStatus(),
      throwsA(predicate((e) => '$e'.contains('app not exist'))),
    );
  });

  test('华为上传解析 urlInfo 并在 PUT 携带签名 headers 与 Content-Length', () async {
    final tmp = File('${Directory.systemTemp.path}/huawei_upload_test.apk')
      ..writeAsBytesSync(List.filled(16, 1));
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });
    final adapter = _UploadAdapter();
    final client = HuaweiClient(
      MarketCredential(type: MarketType.huawei, fields: {
        'clientId': 'cid',
        'clientSecret': 'secret',
        'appId': '123',
      }),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = adapter,
    );

    final res = await client.uploadApk(ApkInfo(
      filePath: tmp.path,
      fileName: 'app.apk',
      size: 16,
      sha256: 'sha',
    ));

    expect(res.ok, isTrue);
    expect(res.refId, 'CN/xxx.apk');
    final put = adapter.requests.firstWhere((r) => r.method == 'PUT' && !r.uri.path.contains('/publish/'));
    expect(put.uri.toString(), 'https://obs.example.com/CN/xxx.apk');
    String? h(String name) => put.headers.entries
        .where((e) => e.key.toLowerCase() == name)
        .map((e) => e.value)
        .firstOrNull
        ?.toString();
    expect(h('authorization'), 'AWS4-HMAC-SHA256 test');
    expect(h('x-amz-content-sha256'), 'hash');
    expect(h('content-length'), '16');
    expect(h('content-type'), 'application/octet-stream');
    expect(put.headers.keys.any((k) => k.toLowerCase() == 'host'), isFalse);

    // 绑定软件包:PUT app-file-info,fileDestUrl 为上传返回的 objectId
    final bind = adapter.requests.firstWhere((r) => r.uri.path.endsWith('/publish/v2/app-file-info'));
    expect(bind.method, 'PUT');
    expect(bind.queryParameters['appId'], '123');
    final bindData = bind.data as Map<String, dynamic>;
    expect(bindData['fileType'], 5);
    final files = bindData['files'] as List;
    expect(files.single, {'fileName': 'app.apk', 'fileDestUrl': 'CN/xxx.apk'});
  });

  test('华为绑定软件包业务错误(字符串 ret)返回失败', () async {
    final tmp = File('${Directory.systemTemp.path}/huawei_upload_bind_err_test.apk')
      ..writeAsBytesSync(List.filled(8, 1));
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });
    final adapter = _UploadAdapter(
      appFileInfoBody: const {
        'ret': '{"code": 204144001, "msg": "invalid apk"}',
      },
    );
    final client = HuaweiClient(
      MarketCredential(type: MarketType.huawei, fields: {
        'clientId': 'cid',
        'clientSecret': 'secret',
        'appId': '123',
      }),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = adapter,
    );

    final res = await client.uploadApk(ApkInfo(
      filePath: tmp.path,
      fileName: 'app.apk',
      size: 8,
      sha256: 'sha',
    ));

    expect(res.ok, isFalse);
    expect(res.error, contains('204144001'));
    expect(res.error, contains('invalid apk'));
  });

  test('华为提审先 PUT 语言信息(newFeatures)再 POST app-submit', () async {
    final adapter = _UploadAdapter();
    final client = HuaweiClient(
      MarketCredential(type: MarketType.huawei, fields: {
        'clientId': 'cid',
        'clientSecret': 'secret',
        'appId': '123',
      }),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = adapter,
    );

    final res = await client.submitReview(updateDesc: ' 修复已知问题 ');

    expect(res.ok, isTrue);
    final lang = adapter.requests.firstWhere((r) => r.uri.path.endsWith('/publish/v2/app-language-info'));
    expect(lang.method, 'PUT');
    expect(lang.queryParameters['appId'], '123');
    expect(lang.data, {'lang': 'zh-CN', 'newFeatures': '修复已知问题'});
    final submit = adapter.requests.firstWhere((r) => r.uri.path.endsWith('/publish/v2/app-submit'));
    expect(submit.method, 'POST');
    expect(submit.queryParameters['appid'], '123');
  });

  test('华为上传地址接口业务错误返回可读信息', () async {
    final tmp = File('${Directory.systemTemp.path}/huawei_upload_err_test.apk')
      ..writeAsBytesSync(List.filled(8, 1));
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });
    final adapter = _UploadAdapter(
      uploadUrlBody: {
        'ret': {'code': 204144654, 'msg': 'invalid param'},
      },
    );
    final client = HuaweiClient(
      MarketCredential(type: MarketType.huawei, fields: {
        'clientId': 'cid',
        'clientSecret': 'secret',
        'appId': '123',
      }),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = adapter,
    );

    final res = await client.uploadApk(ApkInfo(
      filePath: tmp.path,
      fileName: 'app.apk',
      size: 8,
      sha256: 'sha',
    ));

    expect(res.ok, isFalse);
    expect(res.error, contains('204144654'));
    expect(res.error, contains('invalid param'));
  });
}

class _UploadAdapter implements HttpClientAdapter {
  _UploadAdapter({Map<String, dynamic>? uploadUrlBody, this.appFileInfoBody})
      : _uploadUrlBody = uploadUrlBody ??
            {
              'ret': {'code': 0, 'msg': 'success'},
              'urlInfo': {
                'objectId': 'CN/xxx.apk',
                'url': 'https://obs.example.com/CN/xxx.apk',
                'method': 'PUT',
                'headers': {
                  'Authorization': 'AWS4-HMAC-SHA256 test',
                  'x-amz-content-sha256': 'hash',
                  'x-amz-date': '20261228T112450Z',
                  'Host': 'obs.example.com',
                  'user-agent': 'test',
                  'Content-Type': 'application/octet-stream',
                },
              },
            };

  final Map<String, dynamic> _uploadUrlBody;
  final Map<String, dynamic>? appFileInfoBody;
  final List<RequestOptions> requests = [];

  ResponseBody _json(Map<String, dynamic> body) => ResponseBody.fromString(
        jsonEncode(body),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    final uri = options.uri.toString();
    if (options.method == 'PUT') {
      if (uri.contains('/publish/v2/app-file-info')) {
        return _json(appFileInfoBody ?? const {
          'ret': {'code': 0, 'msg': 'success'},
        });
      }
      if (uri.contains('/publish/v2/app-language-info')) {
        return _json(const {
          'ret': {'code': 0, 'msg': 'success'},
        });
      }
      return ResponseBody.fromString('', 200);
    }
    final Map<String, dynamic> body;
    if (uri.contains('/oauth2/v1/token')) {
      body = {'access_token': 'token', 'expires_in': 3600};
    } else if (uri.contains('/publish/v2/upload-url/for-obs')) {
      body = _uploadUrlBody;
    } else {
      body = {
        'ret': {'code': 0, 'msg': 'success'},
      };
    }
    return _json(body);
  }

  @override
  void close({bool force = false}) {}
}
