import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/markets/xiaomi_client.dart';
import 'package:apk_market_uploader/models/apk_info.dart';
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
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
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

  test('小米查询 updateVersion=false 时映射为审核中', () async {
    final adapter = _Adapter({
      'result': 0,
      'message': '查询成功',
      'updateVersion': false,
      'updateInfo': false,
      'packageInfo': {
        'appName': '示例应用',
        'packageName': 'com.example.app',
        'versionName': '1.2.0',
        'versionCode': 120,
      },
    });
    final s = await _client(adapter, pubPem).queryStatus();

    expect(s.ok, isTrue);
    expect(s.status, ReviewStatus.reviewing);
    expect(s.versionName, '1.2.0');
    expect(s.versionCode, 120);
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

  test('小米推送返回 result=0 视为成功', () async {
    final tmp = File('${Directory.systemTemp.path}/xiaomi_push_test.apk')
      ..writeAsBytesSync(List.filled(8, 1));
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });
    final adapter = _Adapter({'message': '提交应用新版本成功', 'result': 0});
    final res = await _client(adapter, pubPem).uploadApk(
      ApkInfo(
        filePath: tmp.path,
        fileName: 'app.apk',
        size: 8,
        md5: 'md5',
      ),
      updateDesc: '新增mini2设备适配',
    );

    expect(res.ok, isTrue);
    expect(adapter.requests.single.path, endsWith('/dev/push'));
  });

  test('小米推送非 0 透出错误码与 message', () async {
    final tmp = File('${Directory.systemTemp.path}/xiaomi_push_fail_test.apk')
      ..writeAsBytesSync(List.filled(8, 1));
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });
    final adapter = _Adapter({'message': '版本号已存在', 'result': -3});
    final res = await _client(adapter, pubPem).uploadApk(
      ApkInfo(
        filePath: tmp.path,
        fileName: 'app.apk',
        size: 8,
        md5: 'md5',
      ),
    );

    expect(res.ok, isFalse);
    expect(res.error, contains('-3'));
    expect(res.error, contains('版本号已存在'));
  });
}
