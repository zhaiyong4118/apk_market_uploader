import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/oppo_client.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body);

  final Map<String, dynamic> body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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

void main() {
  test('OPPO Client ID 位数错误时返回可操作提示', () async {
    final client = OppoClient(
      MarketCredential(
        type: MarketType.oppo,
        fields: {'clientId': '123456', 'clientSecret': 's' * 64},
      ),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = _FakeAdapter({
        'errno': 800002,
        'data': {'message': 'Client Id应该包含19个字符。', 'logid': 123},
      }),
    );

    await expectLater(
      client.queryStatus(),
      throwsA(
        predicate(
          (e) =>
              '$e'.contains('Client Id应该包含19个字符') &&
              '$e'.contains('19位字符串') &&
              '$e'.contains('当前填写 6 位'),
        ),
      ),
    );
  });
}
