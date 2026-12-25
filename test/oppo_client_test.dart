import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/oppo_client.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final Map<String, dynamic> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(handler(options)),
      200,
      headers: const {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

OppoClient _client(_Adapter adapter, {String clientId = '123456'}) {
  return OppoClient(
    MarketCredential(
      type: MarketType.oppo,
      fields: {'clientId': clientId, 'clientSecret': 's' * 64},
    ),
    packageName: 'com.example.app',
    dio: Dio()..httpClientAdapter = adapter,
  );
}

Map<String, dynamic> _tokenOk(RequestOptions o) =>
    {'errno': 0, 'data': {'access_token': 'tk', 'expire_in': 9999999999}};

void main() {
  test('OPPO Client ID 位数错误时返回可操作提示', () async {
    final adapter = _Adapter((_) => {
          'errno': 800002,
          'data': {'message': 'Client Id应该包含19个字符。', 'logid': 123},
        });
    final client = _client(adapter);

    await expectLater(
      client.queryStatus(),
      completion(predicate((s) =>
          s is ApkStatus &&
          !s.ok &&
          '${s.error}'.contains('Client Id应该包含19个字符') &&
          '${s.error}'.contains('19位字符串') &&
          '${s.error}'.contains('当前填写 6 位'))),
    );
  });

  test('OPPO 查询状态走 /resource/v1/app/info 并解析详情', () async {
    final adapter = _Adapter((o) {
      if (o.path.endsWith('/developer/v1/token')) return _tokenOk(o);
      return {
        'errno': 0,
        'data': {
          'version_name': '2.3.0',
          'version_code': '230',
          'audit_status': '444',
          'audit_status_name': '审核不通过',
          'refuse_advice': '图标不合规',
          'update_desc': '修复已知问题',
          'update_time': '2026-12-25 10:00:00',
          'state': '2',
        },
      };
    });
    final client = _client(adapter);

    final s = await client.queryStatus();

    expect(s.ok, isTrue);
    expect(s.versionName, '2.3.0');
    expect(s.versionCode, 230);
    expect(s.status, ReviewStatus.rejected);
    expect(s.auditOpinion, '图标不合规');
    expect(s.updateDesc, '修复已知问题');
    expect(s.updatedAt, '2026-12-25 10:00:00');

    final req = adapter.requests.last;
    expect(req.path, endsWith('/resource/v1/app/info'));
    expect(req.queryParameters['pkg_name'], 'com.example.app');
    final q = req.queryParameters.map((k, v) => MapEntry(k, '$v'));
    final joined = (q.keys.toList()..sort())
        .where((k) => k != 'api_sign')
        .map((k) => '$k=${q[k]}')
        .join('&');
    final expected = Hmac(sha256, utf8.encode('s' * 64))
        .convert(utf8.encode(joined))
        .toString();
    expect(q['api_sign'], expected);
  });
}
