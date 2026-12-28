import 'dart:convert';
import 'dart:io';

import 'package:apk_market_uploader/ui/export_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('export_file_test');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('writeExportFile writes bytes, verifies and remembers directory', () async {
    final prefs = await SharedPreferences.getInstance();
    final path = '${dir.path}/config.json';
    final bytes = utf8.encode('{"version":1}');

    await writeExportFile(
      path: path,
      bytes: bytes,
      prefs: prefs,
      dirKey: kLastProfileExportDir,
      label: '配置已导出',
    );

    expect(await File(path).readAsBytes(), bytes);
    expect(prefs.getString(kLastProfileExportDir), dir.path);
  });

  test('writeExportFile overwrites existing file', () async {
    final prefs = await SharedPreferences.getInstance();
    final path = '${dir.path}/config.json';
    await File(path).writeAsString('old-content');

    await writeExportFile(
      path: path,
      bytes: utf8.encode('new'),
      prefs: prefs,
      dirKey: kLastProfileExportDir,
      label: '配置已导出',
    );

    expect(await File(path).readAsString(), 'new');
  });

  test('writeExportFile throws when target directory does not exist', () async {
    final prefs = await SharedPreferences.getInstance();
    await expectLater(
      writeExportFile(
        path: '${dir.path}/missing/config.json',
        bytes: const [1, 2, 3],
        prefs: prefs,
        dirKey: kLastProfileExportDir,
        label: '配置已导出',
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(prefs.getString(kLastProfileExportDir), isNull);
  });
}
