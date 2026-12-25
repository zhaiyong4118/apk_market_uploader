import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/honor_client.dart';
import 'package:apk_market_uploader/models/apk_status.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

class _FakeHonorAdapter implements HttpClientAdapter {
  _FakeHonorAdapter({this.detailBody});

  /// get-app-detail 的响应;传 null 表示该接口失败(code != 0)。
  final Map<String, dynamic>? detailBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    Map<String, dynamic> body;
    if (path.contains('/auth/token')) {
      body = {'access_token': 'tok', 'expires_in': 3600};
    } else if (path.contains('/get-app-id')) {
      body = {
        'code': 0,
        'msg': 'Success',
        'data': [
          {'packageName': 'com.example.app', 'appId': 104545375},
        ],
      };
    } else if (path.contains('/get-app-current-release')) {
      body = {
        'code': 0,
        'msg': 'Success',
        'data': {
          'releaseId': '2135',
          'auditMessage': '<p>审核通过</p>',
          'appId': 104545375,
          'auditResult': 1,
          'versionName': 'V1.1.33',
          'versionCode': 1133,
        },
      };
    } else if (path.contains('/get-app-detail')) {
      body = detailBody ?? {'code': 500, 'msg': 'detail failed'};
    } else {
      body = {'code': 0, 'msg': 'Success'};
    }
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

HonorClient _client(Map<String, dynamic>? detailBody) {
  final credential = MarketCredential(
    type: MarketType.honor,
    fields: {'clientId': 'cid', 'clientSecret': 'secret'},
  );
  return HonorClient(
    credential,
    packageName: 'com.example.app',
    dio: Dio()..httpClientAdapter = _FakeHonorAdapter(detailBody: detailBody),
  );
}

void main() {
  test('荣耀查询从 get-app-detail 补充发布时间与更新说明', () async {
    final status = await _client({
      'code': 0,
      'msg': 'Success',
      'data': {
        'publishInfo': {'releaseTime': '2026-12-22T17:23:42+0800'},
        'languageInfo': [
          {'languageId': 'zh-CN', 'newFeature': '优化组队体验'},
        ],
      },
    }).queryStatus();

    expect(status.ok, isTrue);
    expect(status.status, ReviewStatus.approved);
    expect(status.versionName, 'V1.1.33');
    expect(status.versionCode, 1133);
    expect(status.updatedAt, '2026-12-22T17:23:42+0800');
    expect(status.updateDesc, '优化组队体验');
  });

  test('荣耀应用详情接口失败时不影响状态查询', () async {
    final status = await _client(null).queryStatus();

    expect(status.ok, isTrue);
    expect(status.status, ReviewStatus.approved);
    expect(status.updatedAt, isNull);
    expect(status.updateDesc, isNull);
  });
}
