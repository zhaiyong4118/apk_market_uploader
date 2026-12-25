import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/xiaomi_client.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);

  final Map<String, dynamic> body;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: const {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

XiaomiClient _client(_Adapter adapter, String pubPem) {
  return XiaomiClient(
    MarketCredential(
      type: MarketType.xiaomi,
      fields: {
        'userName': 'dev@example.com',
        'publicKey': pubPem,
        'privateKey': 'access-password',
      },
    ),
    packageName: 'com.example.app',
    dio: Dio()..httpClientAdapter = adapter,
  );
}

void main() {
  final pubPem = File('test/fixtures/pub.pem').readAsStringSync();

  test('小米查询走 /dev/query 并解析线上版本', () async {
    final adapter = _Adapter({
      'result': 0,
      'message': '查询成功',
      'updateVersion': true,
      'packageInfo': {
        'appName': '示例应用',
        'packageName': 'com.example.app',
        'versionName': '1.2.0',
        'versionCode': 120,
      },
    });
    final s = await _client(adapter, pubPem).queryStatus();

    expect(s.ok, isTrue);
    expect(s.versionName, '1.2.0');
    expect(s.versionCode, 120);
    expect(s.status, ReviewStatus.published);

    final req = adapter.requests.single;
    expect(req.path, endsWith('/dev/query'));
    final form = req.data as FormData;
    final fields = {for (final e in form.fields) e.key: e.value};
    expect(fields.keys, containsAll(['RequestData', 'SIG']));
    final rd = jsonDecode(fields['RequestData']!) as Map;
    expect(rd['packageName'], 'com.example.app');
    expect(rd['userName'], 'dev@example.com');
    expect(fields['SIG'], isNotEmpty);
  });

  test('小米查询无 packageInfo 时视为未上架', () async {
    final adapter = _Adapter({'result': 0, 'create': true, 'message': '查询成功'});
    final s = await _client(adapter, pubPem).queryStatus();

    expect(s.ok, isTrue);
    expect(s.status, ReviewStatus.notFound);
    expect(s.versionName, isNull);
  });

  test('小米查询业务错误透出 message', () async {
    final adapter = _Adapter({
      'result': -7,
      'message': '包名被其他开发者占用，需要进行认领',
    });
    final s = await _client(adapter, pubPem).queryStatus();

    expect(s.ok, isFalse);
    expect(s.error, contains('包名被其他开发者占用'));
  });
}
