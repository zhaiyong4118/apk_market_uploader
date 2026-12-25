import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/vivo_client.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

/// 模拟 vivo 网关:响应不带 Content-Type(与真实接口一致)。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body);

  final Map<String, dynamic> body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: const {},
    );
  }

  @override
  void close({bool force = false}) {}
}

VivoClient _client(_FakeAdapter adapter) => VivoClient(
      const MarketCredential(
        type: MarketType.vivo,
        fields: {'accessKey': 'ak', 'accessSecret': 'as'},
      ),
      packageName: 'com.example.app',
      dio: Dio()..httpClientAdapter = adapter,
    );

void main() {
  test('vivo 响应无 Content-Type 也能解析并映射审核状态', () async {
    final adapter = _FakeAdapter({
      'code': 0,
      'subCode': '0',
      'msg': '成功',
      'data': {
        'versionName': '2.1.0',
        'versionCode': 210,
        'status': 4,
        'saleStatus': 0,
        'unPassReason': '截图不清晰',
        'updateDesc': '新增在线客服',
      },
    });
    final status = await _client(adapter).queryStatus();

    expect(status.ok, isTrue);
    expect(status.status, ReviewStatus.rejected);
    expect(status.versionName, '2.1.0');
    expect(status.versionCode, 210);
    expect(status.auditOpinion, '截图不清晰');
    expect(status.updateDesc, '新增在线客服');

    final data = adapter.last!.data as Map<String, dynamic>;
    expect(data['method'], 'app.query.details');
  });

  test('vivo 审核通过 + 已上架映射为已上架,待上架映射为审核通过', () async {
    final published = await _client(_FakeAdapter({
      'code': 0,
      'subCode': '0',
      'data': {'status': 3, 'saleStatus': 1},
    })).queryStatus();
    expect(published.status, ReviewStatus.published);

    final approved = await _client(_FakeAdapter({
      'code': 0,
      'subCode': '0',
      'data': {'status': 3, 'saleStatus': 0},
    })).queryStatus();
    expect(approved.status, ReviewStatus.approved);
  });

  test('vivo 业务错误 subCode 透出 msg', () async {
    final status = await _client(_FakeAdapter({
      'code': 0,
      'subCode': '11001',
      'msg': '包名不正确，未查询到应用',
    })).queryStatus();

    expect(status.ok, isFalse);
    expect(status.error, contains('包名不正确'));
  });
}
