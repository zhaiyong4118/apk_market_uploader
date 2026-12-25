import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/huawei_client.dart';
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
}
