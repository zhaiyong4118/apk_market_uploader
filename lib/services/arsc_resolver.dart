import 'dart:typed_data';

import 'axml_reader.dart';

/// 单个资源在某个配置下的文件路径。
class ResolvedResource {
  const ResolvedResource({required this.path, required this.density});

  /// APK 内路径(如 `res/mipmap-xxxhdpi-v4/ic_launcher.png`)。
  final String path;

  /// 配置中的屏幕密度(anydpi = 0xfffe, 未设置 = 0)。
  final int density;
}

/// `resources.arsc`(ResTable)最小解析器:按资源 ID 解析文件路径与颜色。
///
/// 仅支持简单(simple)条目,足够解析 `android:icon` 等文件引用资源。
class ArscResolver {
  ArscResolver(Uint8List bytes)
      : _bytes = bytes,
        _bd = ByteData.sublistView(bytes) {
    _parse();
  }

  final Uint8List _bytes;
  final ByteData _bd;

  static const _chunkTable = 0x0002;
  static const _chunkStringPool = 0x0001;
  static const _chunkTablePackage = 0x0200;
  static const _chunkTableType = 0x0201;

  static const _typeReference = 0x01;
  static const _typeString = 0x03;
  static const _typeIntDec = 0x10;
  static const _typeIntHex = 0x11;
  static const _typeColorArgb8 = 0x1c;
  static const _typeColorRgb8 = 0x1d;
  static const _typeColorArgb4 = 0x1e;
  static const _typeColorRgb4 = 0x1f;

  List<String> _valueStrings = const [];
  final List<_Package> _packages = [];

  void _parse() {
    if (_bytes.length < 12 || _u16(0) != _chunkTable) {
      throw const FormatException('非 resources.arsc 格式');
    }
    final headerSize = _u16(2);
    var pos = headerSize;
    while (pos + 8 <= _bytes.length) {
      final type = _u16(pos);
      final size = _u32(pos + 4);
      if (size <= 0) break;
      if (type == _chunkStringPool) {
        _valueStrings = parseStringPool(_bytes, _bd, pos);
      } else if (type == _chunkTablePackage) {
        final pkg = _parsePackage(pos, size);
        if (pkg != null) _packages.add(pkg);
      }
      pos += size;
    }
  }

  _Package? _parsePackage(int start, int size) {
    final headerSize = _u16(start + 2);
    final id = _u32(start + 8) & 0xFF;
    final end = start + size;
    final types = <_TypeChunk>[];
    var pos = start + headerSize;
    while (pos + 8 <= end) {
      final type = _u16(pos);
      final chunkSize = _u32(pos + 4);
      if (chunkSize <= 0) break;
      if (type == _chunkTableType) {
        final t = _parseTypeChunk(pos, chunkSize);
        if (t != null) types.add(t);
      }
      pos += chunkSize;
    }
    return _Package(id, types);
  }

  _TypeChunk? _parseTypeChunk(int start, int size) {
    if (start + 20 > _bytes.length) return null;
    final id = _bytes[start + 8];
    final flags = _bytes[start + 9];
    final entryCount = _u32(start + 12);
    final entriesStart = _u32(start + 16);
    var density = 0;
    final configSize = _u32(start + 20);
    if (configSize >= 16 && start + 20 + 16 <= _bytes.length) {
      density = _u16(start + 20 + 14);
    }
    return _TypeChunk(
      start: start,
      headerSize: _u16(start + 2),
      typeId: id,
      flags: flags,
      entryCount: entryCount,
      entriesStart: entriesStart,
      density: density,
    );
  }

  /// 将资源 ID 解析为所有配置下的文件路径候选。
  List<ResolvedResource> resolvePaths(int resId) {
    final out = <ResolvedResource>[];
    _resolveFiles(resId, out, 0);
    return out;
  }

  void _resolveFiles(int resId, List<ResolvedResource> out, int depth) {
    if (depth > 5) return;
    final pkgId = (resId >> 24) & 0xFF;
    final typeId = (resId >> 16) & 0xFF;
    final entryIndex = resId & 0xFFFF;
    for (final pkg in _packages) {
      if (pkg.id != pkgId) continue;
      for (final t in pkg.types) {
        if (t.typeId != typeId) continue;
        final value = t.readValue(_bytes, entryIndex);
        if (value == null) continue;
        if (value.type == _typeString) {
          if (value.data < _valueStrings.length) {
            out.add(ResolvedResource(
              path: _valueStrings[value.data],
              density: t.density,
            ));
          }
        } else if (value.type == _typeReference) {
          _resolveFiles(value.data, out, depth + 1);
        }
      }
    }
  }

  /// 将颜色资源 ID 解析为 ARGB 整数(失败返回 null)。
  int? resolveColor(int resId) {
    final pkgId = (resId >> 24) & 0xFF;
    final typeId = (resId >> 16) & 0xFF;
    final entryIndex = resId & 0xFFFF;
    for (final pkg in _packages) {
      if (pkg.id != pkgId) continue;
      for (final t in pkg.types) {
        if (t.typeId != typeId) continue;
        final value = t.readValue(_bytes, entryIndex);
        if (value == null) continue;
        switch (value.type) {
          case _typeColorArgb8:
          case _typeColorRgb8:
          case _typeIntDec:
          case _typeIntHex:
            return value.data;
          case _typeColorArgb4:
            final v = value.data;
            final a = (v >> 12) & 0xF;
            final r = (v >> 8) & 0xF;
            final g = (v >> 4) & 0xF;
            final b = v & 0xF;
            return (a << 28) | (a << 24) | (r << 20) | (r << 16) |
                (g << 12) | (g << 8) | (b << 4) | b;
          case _typeColorRgb4:
            final v = value.data;
            final r = (v >> 8) & 0xF;
            final g = (v >> 4) & 0xF;
            final b = v & 0xF;
            return (0xFF << 24) | (r << 20) | (r << 16) | (g << 12) |
                (g << 8) | (b << 4) | b;
          case _typeReference:
            final alias = resolveColor(value.data);
            if (alias != null) return alias;
            break;
        }
      }
    }
    return null;
  }

  int _u16(int o) => _bd.getUint16(o, Endian.little);
  int _u32(int o) => _bd.getUint32(o, Endian.little);
}

class _Package {
  const _Package(this.id, this.types);
  final int id;
  final List<_TypeChunk> types;
}

class _TypeValue {
  const _TypeValue(this.type, this.data);
  final int type;
  final int data;
}

class _TypeChunk {
  const _TypeChunk({
    required this.start,
    required this.headerSize,
    required this.typeId,
    required this.flags,
    required this.entryCount,
    required this.entriesStart,
    required this.density,
  });

  final int start;
  final int headerSize;
  final int typeId;
  final int flags;
  final int entryCount;
  final int entriesStart;
  final int density;

  _TypeValue? readValue(Uint8List bytes, int entryIndex) {
    final bd = ByteData.sublistView(bytes);
    int? entryOffset;
    if ((flags & 0x01) != 0) {
      // 稀疏编码:entryCount 对 (idx u16, offset u16; 单位 4 字节)。
      final pairsBase = start + headerSize;
      for (var i = 0; i < entryCount; i++) {
        final p = pairsBase + i * 4;
        if (p + 4 > bytes.length) break;
        final idx = bd.getUint16(p, Endian.little);
        if (idx == entryIndex) {
          entryOffset = bd.getUint16(p + 2, Endian.little) * 4;
          break;
        }
      }
    } else if (entryIndex < entryCount) {
      final offsetsBase = start + headerSize;
      if ((flags & 0x02) != 0) {
        final o = offsetsBase + entryIndex * 2;
        if (o + 2 > bytes.length) return null;
        final v = bd.getUint16(o, Endian.little);
        if (v != 0xFFFF) entryOffset = v * 4;
      } else {
        final o = offsetsBase + entryIndex * 4;
        if (o + 4 > bytes.length) return null;
        final v = bd.getUint32(o, Endian.little);
        if (v != 0xFFFFFFFF) entryOffset = v;
      }
    }
    if (entryOffset == null) return null;
    final entryPos = start + entriesStart + entryOffset;
    if (entryPos + 8 > bytes.length) return null;
    final entrySize = bd.getUint16(entryPos, Endian.little);
    final entryFlags = bd.getUint16(entryPos + 2, Endian.little);
    if ((entryFlags & 0x0001) != 0) return null; // complex/map entry
    if (entrySize < 8) return null;
    final valuePos = entryPos + entrySize;
    if (valuePos + 8 > bytes.length) return null;
    final dataType = bytes[valuePos + 3];
    final data = bd.getUint32(valuePos + 4, Endian.little);
    return _TypeValue(dataType, data);
  }
}
