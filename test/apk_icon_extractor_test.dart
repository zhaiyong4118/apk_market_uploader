import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/services/apk_icon_extractor.dart';
import 'package:apk_market_uploader/services/arsc_resolver.dart';

/// 构造 UTF-16 字符串池 chunk。
Uint8List _stringPool(List<String> strings) {
  final headerSize = 28;
  final offsetsSize = strings.length * 4;
  final data = BytesBuilder();
  for (final s in strings) {
    final units = s.codeUnits;
    final b = ByteData(2 + units.length * 4 + 2);
    b.setUint16(0, units.length, Endian.little);
    for (var i = 0; i < units.length; i++) {
      b.setUint16(2 + i * 2, units[i], Endian.little);
    }
    data.add(b.buffer.asUint8List(0, 2 + units.length * 2 + 2));
  }
  var dataBytes = data.toBytes();
  final pad = (4 - dataBytes.length % 4) % 4;
  if (pad > 0) dataBytes = Uint8List.fromList([...dataBytes, ...List.filled(pad, 0)]);
  final size = headerSize + offsetsSize + dataBytes.length;
  final out = ByteData(size);
  out.setUint16(0, 0x0001, Endian.little);
  out.setUint16(2, headerSize, Endian.little);
  out.setUint32(4, size, Endian.little);
  out.setUint32(8, strings.length, Endian.little);
  out.setUint32(12, 0, Endian.little);
  out.setUint32(16, 0, Endian.little);
  out.setUint32(20, headerSize + offsetsSize, Endian.little);
  out.setUint32(24, 0, Endian.little);
  // 计算各偏移(数据区)
  var off = 0;
  for (var i = 0; i < strings.length; i++) {
    out.setUint32(headerSize + i * 4, off, Endian.little);
    off += 2 + strings[i].codeUnits.length * 2 + 2;
  }
  final bytes = out.buffer.asUint8List();
  bytes.setRange(headerSize + offsetsSize, size, dataBytes);
  return bytes;
}

/// 构造仅含 icon(字符串路径) 与 color 两个条目的 resources.arsc。
Uint8List _buildArsc({required String iconPath, required int color}) {
  final valuePool = _stringPool([iconPath]);
  const typeId = 1;
  const headerSize = 84; // 20 + ResTable_config(64)

  // Type chunk: offsets(2*4) + entry0(16) + entry1(16)
  const entriesStart = headerSize + 8;
  final chunkSize = entriesStart + 32;
  final typeChunk = ByteData(chunkSize);
  typeChunk.setUint16(0, 0x0201, Endian.little);
  typeChunk.setUint16(2, headerSize, Endian.little);
  typeChunk.setUint32(4, chunkSize, Endian.little);
  typeChunk.setUint8(8, typeId);
  typeChunk.setUint8(9, 0);
  typeChunk.setUint32(12, 2, Endian.little);
  typeChunk.setUint32(16, entriesStart, Endian.little);
  typeChunk.setUint32(20, 64, Endian.little); // config.size
  typeChunk.setUint16(34, 480, Endian.little); // density = xxhdpi
  typeChunk.setUint32(headerSize, 0, Endian.little);
  typeChunk.setUint32(headerSize + 4, 16, Endian.little);

  // entry0: icon -> TYPE_STRING valuePool[0]
  var p = entriesStart;
  typeChunk.setUint16(p, 8, Endian.little);
  typeChunk.setUint16(p + 2, 0, Endian.little);
  typeChunk.setUint32(p + 4, 0, Endian.little);
  typeChunk.setUint16(p + 8, 8, Endian.little);
  typeChunk.setUint8(p + 11, 0x03);
  typeChunk.setUint32(p + 12, 0, Endian.little);
  // entry1: color -> TYPE_INT_COLOR_ARGB8
  p += 16;
  typeChunk.setUint16(p, 8, Endian.little);
  typeChunk.setUint16(p + 2, 0, Endian.little);
  typeChunk.setUint32(p + 4, 1, Endian.little);
  typeChunk.setUint16(p + 8, 8, Endian.little);
  typeChunk.setUint8(p + 11, 0x1c);
  typeChunk.setUint32(p + 12, color, Endian.little);

  // package chunk: headerSize 288
  const pkgHeaderSize = 288;
  final pkgSize = pkgHeaderSize + chunkSize;
  final pkg = ByteData(pkgSize);
  pkg.setUint16(0, 0x0200, Endian.little);
  pkg.setUint16(2, pkgHeaderSize, Endian.little);
  pkg.setUint32(4, pkgSize, Endian.little);
  pkg.setUint32(8, 0x7f, Endian.little);
  final pkgBytes = pkg.buffer.asUint8List();
  pkgBytes.setRange(pkgHeaderSize, pkgSize, typeChunk.buffer.asUint8List());

  final tableSize = 12 + valuePool.length + pkgSize;
  final table = ByteData(tableSize);
  table.setUint16(0, 0x0002, Endian.little);
  table.setUint16(2, 12, Endian.little);
  table.setUint32(4, tableSize, Endian.little);
  table.setUint32(8, 1, Endian.little);
  final bytes = table.buffer.asUint8List();
  bytes.setRange(12, 12 + valuePool.length, valuePool);
  bytes.setRange(12 + valuePool.length, tableSize, pkgBytes);
  return bytes;
}

Uint8List _fakePng() => Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0, 0, 0, 0, 0, 0, 0, 0,
    ]);

Future<String> _writeApk(Map<String, List<int>> files) async {
  final archive = Archive();
  files.forEach((name, data) {
    archive.addFile(ArchiveFile(name, data.length, data));
  });
  final encoded = ZipEncoder().encode(archive)!;
  final dir = await Directory.systemTemp.createTemp('apk_icon_test_');
  final path = '${dir.path}/test.apk';
  await File(path).writeAsBytes(encoded);
  return path;
}

void main() {
  group('ArscResolver', () {
    test('按资源 ID 解析出图标路径与颜色', () {
      final resolver = ArscResolver(_buildArsc(
        iconPath: 'res/mipmap-xxhdpi-v4/ic_launcher.png',
        color: 0xFF112233,
      ));
      final paths = resolver.resolvePaths(0x7f010000);
      expect(paths.length, 1);
      expect(paths.first.path, 'res/mipmap-xxhdpi-v4/ic_launcher.png');
      expect(paths.first.density, 480);
      expect(resolver.resolveColor(0x7f010001), 0xFF112233);
    });
  });

  group('ApkIconExtractor', () {
    test('通过 resources.arsc 解析 android:icon 对应的位图', () async {
      final png = _fakePng();
      final arsc = _buildArsc(
        iconPath: 'res/mipmap-xxhdpi-v4/ic_launcher.png',
        color: 0xFF000000,
      );
      final apk = await _writeApk({
        'resources.arsc': arsc,
        'res/mipmap-xxhdpi-v4/ic_launcher.png': png,
      });
      final icon = await const ApkIconExtractor()
          .extract(apk, iconRef: 0x7f010000);
      expect(icon, isNotNull);
      expect(icon!.bytes, png);
    });

    test('无资源表时按常见文件名扫描图标', () async {
      final png = _fakePng();
      final apk = await _writeApk({
        'res/mipmap-xxxhdpi-v4/ic_launcher.png': png,
        'res/drawable/logo.png': png,
      });
      final icon = await const ApkIconExtractor().extract(apk);
      expect(icon, isNotNull);
      expect(icon!.bytes, png);
    });

    test('非图片内容不会作为图标返回', () async {
      final apk = await _writeApk({
        'res/mipmap-xxxhdpi-v4/ic_launcher.png': '<xml/>'.codeUnits,
      });
      final icon = await const ApkIconExtractor().extract(apk);
      expect(icon, isNull);
    });
  });
}
