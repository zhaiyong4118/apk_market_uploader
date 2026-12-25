import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';

import '../models/apk_info.dart';
import 'apk_icon_extractor.dart';
import 'axml_reader.dart';

/// APK 包体检查:解析元信息 + 应用图标 + 计算摘要。
class ApkInspector {
  /// 打开 APK(zip),解析 AndroidManifest.xml 与 launcher 图标,返回基础信息。
  ///
  /// 解析失败不抛异常,置 [ApkInfo.parseFailed]=true 交由 UI 手填兜底。
  Future<ApkInfo> inspect(String path) async {
    final file = File(path);
    final stat = await file.stat();
    final fileName = path.split(Platform.pathSeparator).last;
    String? packageName;
    String? versionName;
    int? versionCode;
    Uint8List? iconBytes;
    int? iconBackgroundColor;
    var parseFailed = false;
    try {
      final manifestBytes = _readAndroidManifest(path);
      final parsed = AxmlReader(manifestBytes).parse();
      packageName = parsed.packageName;
      versionName = parsed.versionName;
      versionCode = parsed.versionCode;
      try {
        final icon = await const ApkIconExtractor().extract(
          path,
          iconRef: parsed.iconRef,
          iconPath: parsed.iconPath,
        );
        iconBytes = icon?.bytes;
        iconBackgroundColor = icon?.backgroundColor;
      } catch (_) {
        // 图标解析失败不影响主流程
      }
    } catch (_) {
      parseFailed = true;
    }
    return ApkInfo(
      filePath: path,
      fileName: fileName,
      size: stat.size,
      packageName: packageName,
      versionName: versionName,
      versionCode: versionCode,
      parseFailed: parseFailed,
      iconBytes: iconBytes,
      iconBackgroundColor: iconBackgroundColor,
    );
  }

  /// 流式计算 MD5(小米/vivo 校验)。
  Future<String> computeMd5(String path) =>
      _hex(md5.bind(File(path).openRead()).first);

  /// 流式计算 SHA-256(华为/荣耀 上传地址)。
  Future<String> computeSha256(String path) =>
      _hex(sha256.bind(File(path).openRead()).first);

  Future<String> _hex(Future<Digest> f) async {
    final d = await f;
    final sb = StringBuffer();
    for (final b in d.bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  Uint8List _readAndroidManifest(String path) {
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeBuffer(input);
      final entry = archive.findFile('AndroidManifest.xml');
      if (entry == null) {
        throw const FormatException('APK 内无 AndroidManifest.xml');
      }
      final data = entry.content;
      return data is Uint8List ? data : Uint8List.fromList(data as List<int>);
    } finally {
      input.close();
    }
  }
}
