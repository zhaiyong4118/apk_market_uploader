import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/services/app_logger.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('app_logger_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('日志写入按日期命名的文件并追加内容', () async {
    final logger = AppLogger(baseDir: tempDir);
    logger.log('net', '第一条');
    logger.log('upload', '第二条');
    await logger.flush();

    final files = await logger.files();
    expect(files, hasLength(1));
    final name = files.single.uri.pathSegments.last;
    final now = DateTime.now();
    final today = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    expect(name, '$today.log');

    final content = await files.single.readAsString();
    expect(content, contains('[net] 第一条'));
    expect(content, contains('[upload] 第二条'));
    expect(content.split('\n').where((l) => l.isNotEmpty), hasLength(2));
  });

  test('导出日志打包为 zip 且保留按日期文件名', () async {
    final logger = AppLogger(baseDir: tempDir);
    logger.log('net', '响应内容');
    final bytes = await logger.exportZip();

    expect(bytes, isNotNull);
    final archive = ZipDecoder().decodeBuffer(
      InputStream(bytes!),
    );
    expect(archive.files, hasLength(1));
    final file = archive.files.single;
    expect(file.name, endsWith('.log'));
    final text = utf8.decode(file.content as List<int>);
    expect(text, contains('响应内容'));
  });

  test('无日志时导出返回 null', () async {
    final logger = AppLogger(baseDir: tempDir);
    expect(await logger.exportZip(), isNull);
  });
}
