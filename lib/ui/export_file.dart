import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';

/// 记住最近一次导出目录的首选项键(配置与日志分开记忆)。
const kLastProfileExportDir = 'last_export_dir';
const kLastLogExportDir = 'last_log_export_dir';

/// 写入导出文件、回读校验落盘内容，并记住所在目录供下次保存窗口定位。
/// 写入失败或校验不一致时抛出异常；成功返回写入字节数。
Future<int> writeExportFile({
  required String path,
  required List<int> bytes,
  required SharedPreferences prefs,
  required String dirKey,
  required String label,
}) async {
  final file = File(path);
  await file.writeAsBytes(bytes, flush: true);
  final written = await file.readAsBytes();
  if (written.length != bytes.length) {
    throw StateError(
      '写入校验失败（实际 ${written.length} 字节，期望 ${bytes.length} 字节）',
    );
  }
  for (var i = 0; i < bytes.length; i++) {
    if (written[i] != bytes[i]) {
      throw StateError('写入校验失败（第 ${i + 1} 字节不一致）');
    }
  }
  await prefs.setString(dirKey, file.parent.path);
  AppLogger.instance.log('export', '$label: $path (${bytes.length} 字节)');
  return bytes.length;
}
