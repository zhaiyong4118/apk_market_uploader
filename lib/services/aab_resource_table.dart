import 'dart:convert';
import 'dart:typed_data';

import 'aab_manifest_reader.dart';
import 'arsc_resolver.dart';

/// AAB `resources.pb`(aapt2 `ResourceTable` proto)最小解析器。
///
/// 按资源引用(ID 或名称)解析出各配置下的文件路径与颜色,替代 APK 的 `resources.arsc`。
class AabResourceTable {
  AabResourceTable(Uint8List bytes) {
    for (final f in protoFields(bytes)) {
      // ResourceTable.package = 2
      if (f.number == 2 && f.bytes != null) {
        _parsePackage(f.bytes!);
      }
    }
  }

  final Map<int, _AabEntry> _byId = {};
  final Map<String, _AabEntry> _byName = {};
  final Map<String, _AabEntry> _byShortName = {};

  /// 将资源引用解析为所有配置下的文件路径候选(含引用链)。
  List<ResolvedResource> resolveFiles({int? id, String? name}) {
    final out = <ResolvedResource>[];
    _collectFiles(id: id, name: name, out: out, depth: 0, seen: {});
    return out;
  }

  /// 将颜色资源引用解析为 ARGB 整数(失败返回 null)。
  int? resolveColor({int? id, String? name}) =>
      _collectColor(id: id, name: name, depth: 0, seen: {});

  void _parsePackage(Uint8List bytes) {
    var pkgId = 0;
    var pkgName = '';
    final types = <Uint8List>[];
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 1:
          pkgId = _uintMessage(f.bytes);
        case 2:
          pkgName = _utf8(f.bytes);
        case 3:
          if (f.bytes != null) types.add(f.bytes!);
      }
    }
    for (final t in types) {
      _parseType(t, pkgId, pkgName);
    }
  }

  void _parseType(Uint8List bytes, int pkgId, String pkgName) {
    var typeId = 0;
    var typeName = '';
    final entries = <Uint8List>[];
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 1:
          typeId = _uintMessage(f.bytes);
        case 2:
          typeName = _utf8(f.bytes);
        case 3:
          if (f.bytes != null) entries.add(f.bytes!);
      }
    }
    for (final e in entries) {
      _parseEntry(e, pkgId, pkgName, typeId, typeName);
    }
  }

  void _parseEntry(
    Uint8List bytes,
    int pkgId,
    String pkgName,
    int typeId,
    String typeName,
  ) {
    int? entryId;
    var entryName = '';
    final values = <_AabValue>[];
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 1:
          if (f.bytes != null) entryId = _uintMessage(f.bytes);
        case 2:
          entryName = _utf8(f.bytes);
        case 6:
          if (f.bytes != null) {
            final v = _parseConfigValue(f.bytes!);
            if (v != null) values.add(v);
          }
      }
    }
    if (entryName.isEmpty && entryId == null) return;
    final entry = _AabEntry(entryId: entryId, name: entryName, values: values);
    if (entryId != null && pkgId > 0 && typeId > 0) {
      _byId[(pkgId << 24) | (typeId << 16) | (entryId & 0xFFFF)] = entry;
    }
    if (pkgName.isNotEmpty && typeName.isNotEmpty && entryName.isNotEmpty) {
      _byName['$pkgName:$typeName/$entryName'] = entry;
      _byShortName['$typeName/$entryName'] = entry;
    }
  }

  _AabValue? _parseConfigValue(Uint8List bytes) {
    var density = 0;
    Uint8List? itemBytes;
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 1:
          density = _densityOf(f.bytes);
        case 2:
          itemBytes = _itemOfValue(f.bytes);
      }
    }
    if (itemBytes == null) return null;
    return _parseItem(itemBytes, density);
  }

  _AabValue? _parseItem(Uint8List bytes, int density) {
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 1:
          return _parseReference(f.bytes, density);
        case 5:
          return _parseFileReference(f.bytes, density);
        case 7:
          final color = _parsePrimitiveColor(f.bytes);
          return color == null ? null : _AabValue(color: color, density: density);
      }
    }
    return null;
  }

  _AabValue? _parseReference(Uint8List? bytes, int density) {
    if (bytes == null) return null;
    int? id;
    String? name;
    for (final f in protoFields(bytes)) {
      switch (f.number) {
        case 2:
          if (f.wireType == 0 && f.varint != 0) id = f.varint;
        case 3:
          final s = _utf8(f.bytes);
          if (s.isNotEmpty) name = s;
      }
    }
    if (id == null && name == null) return null;
    return _AabValue(refId: id, refName: name, density: density);
  }

  _AabValue? _parseFileReference(Uint8List? bytes, int density) {
    if (bytes == null) return null;
    for (final f in protoFields(bytes)) {
      if (f.number != 1) continue;
      final path = _utf8(f.bytes);
      if (path.isNotEmpty) return _AabValue(path: path, density: density);
    }
    return null;
  }

  int? _parsePrimitiveColor(Uint8List? bytes) {
    if (bytes == null) return null;
    for (final f in protoFields(bytes)) {
      if (f.wireType != 0) continue;
      final v = f.varint;
      switch (f.number) {
        case 9:
          return v & 0xFFFFFFFF;
        case 10:
          return 0xFF000000 | (v & 0xFFFFFF);
        case 11:
          final a = (v >> 12) & 0xF;
          final r = (v >> 8) & 0xF;
          final g = (v >> 4) & 0xF;
          final b = v & 0xF;
          return (a << 28) | (a << 24) | (r << 20) | (r << 16) | (g << 12) | (g << 8) | (b << 4) | b;
        case 12:
          final r = (v >> 8) & 0xF;
          final g = (v >> 4) & 0xF;
          final b = v & 0xF;
          return 0xFF000000 | (r << 20) | (r << 16) | (g << 12) | (g << 8) | (b << 4) | b;
      }
    }
    return null;
  }

  void _collectFiles({
    int? id,
    String? name,
    required List<ResolvedResource> out,
    required int depth,
    required Set<_AabEntry> seen,
  }) {
    if (depth > 6) return;
    final entry = _find(id: id, name: name);
    if (entry == null || !seen.add(entry)) return;
    for (final v in entry.values) {
      if (v.path != null) {
        out.add(ResolvedResource(path: v.path!, density: v.density));
      } else if (v.refId != null || v.refName != null) {
        _collectFiles(
          id: v.refId,
          name: v.refName,
          out: out,
          depth: depth + 1,
          seen: seen,
        );
      }
    }
  }

  int? _collectColor({
    int? id,
    String? name,
    required int depth,
    required Set<_AabEntry> seen,
  }) {
    if (depth > 6) return null;
    final entry = _find(id: id, name: name);
    if (entry == null || !seen.add(entry)) return null;
    for (final v in entry.values) {
      if (v.color != null) return v.color;
      final next = _collectColor(
        id: v.refId,
        name: v.refName,
        depth: depth + 1,
        seen: seen,
      );
      if (next != null) return next;
    }
    return null;
  }

  _AabEntry? _find({int? id, String? name}) {
    if (id != null && id != 0) {
      final e = _byId[id];
      if (e != null) return e;
    }
    if (name == null || name.isEmpty) return null;
    var n = name;
    if (n.startsWith('@')) n = n.substring(1);
    if (n.startsWith('*')) n = n.substring(1);
    final direct = _byName[n];
    if (direct != null) return direct;
    final slash = n.indexOf('/');
    final colon = n.lastIndexOf(':', slash < 0 ? n.length : slash);
    final short = colon >= 0 ? n.substring(colon + 1) : n;
    return _byShortName[short];
  }

  int _densityOf(Uint8List? configBytes) {
    if (configBytes == null) return 0;
    for (final f in protoFields(configBytes)) {
      // Configuration.density = 18
      if (f.number == 18 && f.wireType == 0) return f.varint;
    }
    return 0;
  }

  Uint8List? _itemOfValue(Uint8List? valueBytes) {
    if (valueBytes == null) return null;
    for (final f in protoFields(valueBytes)) {
      // Value.item = 4
      if (f.number == 4 && f.bytes != null) return f.bytes;
    }
    return null;
  }

  int _uintMessage(Uint8List? bytes) {
    if (bytes == null) return 0;
    for (final f in protoFields(bytes)) {
      if (f.number == 1 && f.wireType == 0) return f.varint;
    }
    return 0;
  }

  String _utf8(Uint8List? bytes) =>
      bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
}

class _AabValue {
  const _AabValue({
    this.path,
    this.refId,
    this.refName,
    this.color,
    required this.density,
  });

  final String? path;
  final int? refId;
  final String? refName;
  final int? color;
  final int density;
}

class _AabEntry {
  const _AabEntry({
    this.entryId,
    required this.name,
    required this.values,
  });

  final int? entryId;
  final String name;
  final List<_AabValue> values;
}
