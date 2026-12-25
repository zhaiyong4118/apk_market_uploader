import 'dart:convert';
import 'dart:typed_data';

/// 解析后的二进制 XML 属性。
class AxmlAttr {
  const AxmlAttr({
    required this.name,
    required this.rawValue,
    required this.type,
    required this.data,
    required this.string,
  });

  final String name;

  /// rawValue 字符串池索引(无效时为 0xFFFFFFFF)。
  final int rawValue;

  /// typedValue 类型(TYPE_REFERENCE / TYPE_STRING / TYPE_INT_DEC ...)。
  final int type;

  /// typedValue 数据(引用资源 ID / 整数 / 字符串索引)。
  final int data;

  /// 字符串形式的值(若可解析)。
  final String? string;

  bool get isReference => type == AxmlReader.typeReference;

  /// 资源引用 ID(TYPE_REFERENCE 时有效)。
  int? get reference => isReference ? data : null;
}

/// 编译后的 `AndroidManifest.xml`(二进制 AXML)解析结果。
class AxmlManifest {
  const AxmlManifest({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
    this.iconRef,
    this.iconPath,
  });

  final String? packageName;
  final int? versionCode;
  final String? versionName;

  /// `<application android:icon>` 的资源引用 ID(如 0x7f0e0001)。
  final int? iconRef;

  /// `<application android:icon>` 直接写成字符串路径时的值。
  final String? iconPath;
}

class AxmlReader {
  AxmlReader(Uint8List bytes)
      : _bd = ByteData.sublistView(bytes),
        _bytes = bytes;

  final ByteData _bd;
  final Uint8List _bytes;

  static const _xmlHeaderType = 0x0003;
  static const _chunkStartElement = 0x0102;

  static const typeReference = 0x01;
  static const typeString = 0x03;
  static const typeIntDec = 0x10;

  List<String>? _strings;

  /// 解析根节点属性与 `<application android:icon>`;失败抛出 [FormatException]。
  AxmlManifest parse() {
    final headerType = _u16(0);
    if (headerType != _xmlHeaderType) {
      throw const FormatException('非 AXML 格式');
    }
    final strings = _ensureStrings();
    AxmlManifest? manifest;
    int? iconRef;
    String? iconPath;

    for (final (name, attrs) in _elements(strings)) {
      if (name == 'manifest' && manifest == null) {
        manifest = _parseManifestAttrs(attrs);
      } else if (name == 'application') {
        for (final a in attrs) {
          if (a.name != 'icon') continue;
          if (a.isReference) {
            iconRef = a.data;
          } else if (a.string != null) {
            iconPath = a.string;
          }
        }
      }
    }
    if (manifest == null) {
      throw const FormatException('未找到 <manifest> 节点');
    }
    return AxmlManifest(
      packageName: manifest.packageName,
      versionCode: manifest.versionCode,
      versionName: manifest.versionName,
      iconRef: iconRef,
      iconPath: iconPath,
    );
  }

  /// 查找首个指定元素的指定属性(用于解析 adaptive-icon 等资源 XML)。
  AxmlAttr? findAttr(String tag, String attrName) {
    final strings = _ensureStrings();
    for (final (name, attrs) in _elements(strings)) {
      if (name != tag) continue;
      for (final a in attrs) {
        if (a.name == attrName) return a;
      }
    }
    return null;
  }

  List<String> _ensureStrings() {
    final cached = _strings;
    if (cached != null) return cached;
    // AXML 头为 8 字节 ResChunk_header,字符串池紧随其后。
    final parsed = parseStringPool(_bytes, _bd, 8);
    _strings = parsed;
    return parsed;
  }

  /// 遍历所有 start element 节点,产出 (元素名, 属性列表)。
  Iterable<(String, List<AxmlAttr>)> _elements(List<String> strings) sync* {
    final poolSize = _u32(12);
    var pos = 8 + poolSize;
    while (pos + 8 <= _bytes.length) {
      final type = _u16(pos);
      final size = _u32(pos + 4);
      if (size <= 0) break;
      if (type == _chunkStartElement) {
        final headerSize = _u16(pos + 2);
        final attrExt = pos + headerSize;
        if (attrExt + 20 > _bytes.length) break;
        final nameIdx = _u32(attrExt + 4);
        if (nameIdx >= strings.length) {
          pos += size;
          continue;
        }
        final attrCount = _u16(attrExt + 12);
        final attrSize = _u16(attrExt + 10);
        final attrStart = _u16(attrExt + 8);
        final firstAttr = attrExt + attrStart;
        final attrs = <AxmlAttr>[];
        for (var i = 0; i < attrCount; i++) {
          final a = firstAttr + i * attrSize;
          if (a + 20 > _bytes.length) break;
          final anIdx = _u32(a + 4);
          if (anIdx >= strings.length) continue;
          final raw = _u32(a + 8);
          final dataType = _bytes[a + 15];
          final data = _u32(a + 16);
          String? str;
          if (raw != 0xFFFFFFFF && raw < strings.length) {
            str = strings[raw];
          } else if (dataType == typeString && data < strings.length) {
            str = strings[data];
          }
          attrs.add(AxmlAttr(
            name: strings[anIdx],
            rawValue: raw,
            type: dataType,
            data: data,
            string: str,
          ));
        }
        yield (strings[nameIdx], attrs);
      }
      pos += size;
    }
  }

  AxmlManifest _parseManifestAttrs(List<AxmlAttr> attrs) {
    String? packageName;
    int? versionCode;
    String? versionName;
    for (final a in attrs) {
      switch (a.name) {
        case 'package':
          packageName = a.string;
          break;
        case 'versionName':
          versionName = a.string;
          break;
        case 'versionCode':
          versionCode = _attrInt(a);
          break;
      }
    }
    return AxmlManifest(
      packageName: packageName,
      versionCode: versionCode,
      versionName: versionName,
    );
  }

  int? _attrInt(AxmlAttr a) {
    if (a.type == typeIntDec || a.type == typeReference) {
      return a.data;
    }
    if (a.type == typeString) {
      final s = a.string;
      return s == null ? null : int.tryParse(s.trim());
    }
    final s = a.string;
    return s == null ? null : int.tryParse(s.trim());
  }

  int _u16(int o) => _bd.getUint16(o, Endian.little);
  int _u32(int o) => _bd.getUint32(o, Endian.little);
}

/// 解析二进制 XML / resources.arsc 中的 ResStringPool chunk,返回字符串列表。
List<String> parseStringPool(Uint8List bytes, ByteData bd, int poolOffset) {
  final count = bd.getUint32(poolOffset + 8, Endian.little);
  final flags = bd.getUint32(poolOffset + 16, Endian.little);
  final stringsStart = bd.getUint32(poolOffset + 20, Endian.little);
  final headerSize = bd.getUint16(poolOffset + 2, Endian.little);
  final isUtf8 = (flags & 0x100) != 0;
  final offsetsBase = poolOffset + headerSize;
  final dataBase = poolOffset + stringsStart;

  final out = <String>[];
  for (var i = 0; i < count; i++) {
    final off = bd.getUint32(offsetsBase + i * 4, Endian.little);
    final p = dataBase + off;
    if (p < 0 || p >= bytes.length) {
      out.add('');
      continue;
    }
    out.add(isUtf8 ? _readUtf8(bytes, p) : _readUtf16(bytes, bd, p));
  }
  return out;
}

String _readUtf16(Uint8List bytes, ByteData bd, int p) {
  var len = bd.getUint16(p, Endian.little);
  var at = p + 2;
  if ((len & 0x8000) != 0) {
    len = ((len & 0x7FFF) << 16) |
        bd.getUint16(at, Endian.little);
    at += 2;
  }
  final units = <int>[];
  for (var i = 0; i < len; i++) {
    final o = at + i * 2;
    if (o + 2 > bytes.length) break;
    units.add(bd.getUint16(o, Endian.little));
  }
  return String.fromCharCodes(units);
}

String _readUtf8(Uint8List bytes, int p) {
  var at = p;
  // 跳过字符长度(1 或 2 字节)
  final b = bytes[at];
  at += (b & 0x80) != 0 ? 2 : 1;
  // 字节长度
  final lenHigh = bytes[at];
  int byteLen;
  if ((lenHigh & 0x80) != 0) {
    byteLen = ((lenHigh & 0x7F) << 8) | bytes[at + 1];
    at += 2;
  } else {
    byteLen = lenHigh;
    at += 1;
  }
  final end = (at + byteLen).clamp(at, bytes.length);
  return utf8.decode(bytes.sublist(at, end), allowMalformed: true);
}
