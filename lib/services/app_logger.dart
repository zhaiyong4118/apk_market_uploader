import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

/// 本地文件日志:按日期分文件写入 `Application Support/logs/yyyy-MM-dd.log`,
/// 失败静默(日志不能影响主流程),支持打包导出 zip。
class AppLogger {
  /// [baseDir] 仅用于测试注入,生产走 [getApplicationSupportDirectory]。
  AppLogger({this.baseDir});

  /// 全局实例。
  static final AppLogger instance = AppLogger();

  final Directory? baseDir;
  Future<Directory>? _dirFuture;
  Future<void> _queue = Future.value();

  Future<Directory> _dir() {
    return _dirFuture ??= () async {
      final base = baseDir ?? await getApplicationSupportDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}logs');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }();
  }

  static String _dateName(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _clock(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}:'
      '${d.second.toString().padLeft(2, '0')}.'
      '${d.millisecond.toString().padLeft(3, '0')}';

  /// 追加一条日志(异步串行写入)。
  void log(String tag, String message) {
    final now = DateTime.now();
    final line = '[${_dateName(now)} ${_clock(now)}] [$tag] $message\n';
    _queue = _queue.then((_) => _append(now, line)).catchError((_) {});
  }

  Future<void> _append(DateTime now, String line) async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/${_dateName(now)}.log');
      await file.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // 忽略写日志失败。
    }
  }

  /// 等待队列中的日志全部落盘。
  Future<void> flush() => _queue;

  /// 全部日志文件(按日期升序)。
  Future<List<File>> files() async {
    final dir = await _dir();
    if (!await dir.exists()) return [];
    final list = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.log'))
        .cast<File>()
        .toList();
    list.sort((a, b) => a.path.compareTo(b.path));
    return list;
  }

  /// 把所有按日期文件打成一个 zip;无日志时返回 null。
  Future<List<int>?> exportZip() async {
    await flush();
    final list = await files();
    if (list.isEmpty) return null;
    final archive = Archive();
    for (final file in list) {
      final bytes = await file.readAsBytes();
      final name = file.uri.pathSegments.last;
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    return ZipEncoder().encode(archive);
  }
}
