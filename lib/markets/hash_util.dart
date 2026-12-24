import 'dart:io';

import 'package:crypto/crypto.dart';

/// 市场客户端通用的文件摘要工具(流式,适配大包)。

String toHex(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

Future<String> sha256File(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return toHex(digest.bytes);
}

Future<String> md5File(String path) async {
  final digest = await md5.bind(File(path).openRead()).first;
  return toHex(digest.bytes);
}
