import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import 'theme.dart';

/// 标题栏:导出本地日志(按日期分文件的 .log 打成 zip)。
class LogExportAction extends StatelessWidget {
  const LogExportAction({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => exportLogsToFile(context),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      icon: const Icon(Icons.receipt_long_outlined, size: 14),
      label: const Text('日志'),
    );
  }
}

void _snack(
  ScaffoldMessengerState messenger,
  String msg, {
  bool error = false,
}) {
  messenger.showSnackBar(
    SnackBar(
      content: Text(msg),
      duration: Duration(seconds: error ? 4 : 3),
      backgroundColor: error ? AppColors.danger : null,
    ),
  );
}

String _two(int v) => v.toString().padLeft(2, '0');

/// 将所有按日期分文件的日志打包导出为 zip。
Future<void> exportLogsToFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);

  List<int>? bytes;
  try {
    bytes = await AppLogger.instance.exportZip();
  } catch (e) {
    _snack(messenger, '读取日志失败: $e', error: true);
    return;
  }
  if (bytes == null) {
    _snack(messenger, '暂无日志');
    return;
  }

  final now = DateTime.now();
  final stamp = '${now.year}${_two(now.month)}${_two(now.day)}_'
      '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
  String? path;
  try {
    path = await FilePicker.platform.saveFile(
      dialogTitle: '导出日志',
      fileName: 'apk_market_uploader_logs_$stamp.zip',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
  } catch (e) {
    _snack(messenger, '打开保存窗口失败: $e', error: true);
    return;
  }
  if (path == null) return;
  if (!path.toLowerCase().endsWith('.zip')) path = '$path.zip';

  try {
    await File(path).writeAsBytes(bytes, flush: true);
    _snack(messenger, '已导出日志到 $path');
  } catch (e) {
    _snack(messenger, '写入文件失败: $e', error: true);
  }
}
