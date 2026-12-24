import 'dart:convert';
import 'dart:typed_data';

/// 编译后的 `AndroidManifest.xml`(二进制 AXML)最小解析器。
///
/// 仅提取 `<manifest>` 根节点的 `package`、`android:versionCode`、
/// `android:versionName` 三个属性,不解析 resources.arsc。
class AxmlManifest {
  const AxmlManifest({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
  });

  final String? packageName;
  final int? versionCode;
  final String? versionName;
}

class AxmlReader {
  AxmlReader(Uint8List bytes)
      : _bd = ByteData.sublistView(bytes),
        _bytes = bytes;

  final ByteData _bd;
  final Uint8List _bytes;

  static const _xmlHeaderType = 0x0003;
  static const _chunkStartElement = 0x0102;

  static const _typeReference = 0x01;
  static const _typeString = 0x03;
  static const _typeIntDec = 0x10;

  static const _utf8Flag = 0x100;

  /// 解析根节点属性;失败抛出 [FormatException] 交由调用方兜底。
  AxmlManifest parse() {
    final headerType = _u16(0);
    if (headerType != _xmlHeaderType) {
      throw const FormatException('非 AXML 格式');
    }
    // AXML 头为 8 字节 ResChunk_header,字符串池紧随其后。
    final poolOffset = 8;
    final strings = _parseStringPool(poolOffset);

    // 从字符串池之后开始遍历节点 chunk。
    final poolSize = _u32(poolOffset + 4);
    var pos = poolOffset + poolSize;
    while (pos + 8 <= _bytes.length) {
      final type = _u16(pos);
      final size = _u32(pos + 4);
      if (size <= 0) break;
      if (type == _chunkStartElement) {
        final manifest = _tryManifest(pos, strings);
        if (manifest != null) return manifest;
      }
      pos += size;
    }
    throw const FormatException('未找到 <manifest> 节点');
  }

  AxmlManifest? _tryManifest(int nodeStart, List<String> strings) {
    final headerSize = _u16(nodeStart + 2);
    final attrExt = nodeStart + headerSize;
    final nameIdx = _u32(attrExt + 4);
    if (nameIdx >= strings.length || strings[nameIdx] != 'manifest') {
      return null;
    }

    final attrCount = _u16(attrExt + 12);
    final attrSize = _u16(attrExt + 10);
    final attrStart = _u16(attrExt + 8);
    final firstAttr = attrExt + attrStart;

    String? packageName;
    int? versionCode;
    String? versionName;

    for (var i = 0; i < attrCount; i++) {
      final a = firstAttr + i * attrSize;
      final nameIndex = _u32(a + 4);
      if (nameIndex >= strings.length) continue;
      final attrName = strings[nameIndex];
      switch (attrName) {
        case 'package':
          packageName = _attrString(a, strings);
          break;
        case 'versionName':
          versionName = _attrString(a, strings);
          break;
        case 'versionCode':
          versionCode = _attrInt(a, strings);
          break;
      }
    }

    if (packageName == null && versionName == null && versionCode == null) {
      return null;
    }
    return AxmlManifest(
      packageName: packageName,
      versionCode: versionCode,
      versionName: versionName,
    );
  }

  /// rawValue(字符串索引)优先,回退 typedValue.TYPE_STRING。
  String? _attrString(int attr, List<String> strings) {
    final raw = _u32(attr + 8);
    if (raw != 0xFFFFFFFF && raw < strings.length) return strings[raw];
    final dataType = _bytes[attr + 15];
    final data = _u32(attr + 16);
    if (dataType == _typeString && data < strings.length) {
      return strings[data];
    }
    return null;
  }

  int? _attrInt(int attr, List<String> strings) {
    final dataType = _bytes[attr + 15];
    final data = _u32(attr + 16);
    if (dataType == _typeIntDec || dataType == _typeReference) {
      return data;
    }
    if (dataType == _typeString && data < strings.length) {
      return int.tryParse(strings[data]);
    }
    // 字符串型 rawValue 兜底
    final s = _attrString(attr, strings);
    return s == null ? null : int.tryParse(s.trim());
  }

  List<String> _parseStringPool(int poolOffset) {
    final count = _u32(poolOffset + 8);
    final flags = _u32(poolOffset + 16);
    final stringsStart = _u32(poolOffset + 20);
    final isUtf8 = (flags & _utf8Flag) != 0;
    final offsetsBase = poolOffset + 28;
    final dataBase = poolOffset + stringsStart;

    final out = <String>[];
    for (var i = 0; i < count; i++) {
      final off = _u32(offsetsBase + i * 4);
      out.add(isUtf8 ? _readUtf8(dataBase + off) : _readUtf16(dataBase + off));
    }
    return out;
  }

  String _readUtf16(int p) {
    var len = _u16(p);
    var at = p + 2;
    if ((len & 0x8000) != 0) {
      len = ((len & 0x7FFF) << 16) | _u16(at);
      at += 2;
    }
    final units = <int>[];
    for (var i = 0; i < len; i++) {
      units.add(_u16(at + i * 2));
    }
    return String.fromCharCodes(units);
  }

  String _readUtf8(int p) {
    var at = p;
    // 跳过字符长度(1 或 2 字节)
    var b = _bytes[at];
    if ((b & 0x80) != 0) at += 2; else at += 1;
    // 字节长度
    final lenHigh = _bytes[at];
    int byteLen;
    if ((lenHigh & 0x80) != 0) {
      byteLen = ((lenHigh & 0x7F) << 8) | _bytes[at + 1];
      at += 2;
    } else {
      byteLen = lenHigh;
      at += 1;
    }
    return utf8.decode(_bytes.sublist(at, at + byteLen), allowMalformed: true);
  }

  int _u16(int o) => _bd.getUint16(o, Endian.little);
  int _u32(int o) => _bd.getUint32(o, Endian.little);
}
