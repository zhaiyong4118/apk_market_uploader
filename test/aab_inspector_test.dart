import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/services/aab_inspector.dart';

const _androidNs = 'http://schemas.android.com/apk/res/android';

Uint8List _varint(int value) {
  final out = <int>[];
  var v = value;
  while (v >= 0x80) {
    out.add((v & 0x7F) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return Uint8List.fromList(out);
}

Uint8List _concat(List<List<int>> parts) {
  final out = <int>[];
  for (final p in parts) {
    out.addAll(p);
  }
  return Uint8List.fromList(out);
}

Uint8List _tag(int field, int wire) => _varint((field << 3) | wire);

Uint8List _fieldVarint(int field, int value) =>
    _concat([_tag(field, 0), _varint(value)]);

Uint8List _fieldBytes(int field, List<int> bytes) =>
    _concat([_tag(field, 2), _varint(bytes.length), bytes]);

Uint8List _fieldString(int field, String value) =>
    _fieldBytes(field, utf8.encode(value));

/// aapt.pb.Item{ref: Reference{id, name}}
List<int> _itemRef({int? id, String? name}) =>
    _fieldBytes(1, _concat([
      if (id != null) _fieldVarint(2, id),
      if (name != null) _fieldString(3, name),
    ]));

/// aapt.pb.XmlAttribute
Uint8List _xmlAttr(
  String name, {
  String ns = '',
  String value = '',
  List<int>? compiled,
}) =>
    _concat([
      if (ns.isNotEmpty) _fieldString(1, ns),
      _fieldString(2, name),
      if (value.isNotEmpty) _fieldString(3, value),
      if (compiled != null) _fieldBytes(6, compiled),
    ]);

/// aapt.pb.XmlNode{element: XmlElement}
Uint8List _xmlNode(
  String name, {
  List<Uint8List> attrs = const [],
  List<Uint8List> children = const [],
}) =>
    _fieldBytes(
      1,
      _concat([
        _fieldString(3, name),
        for (final a in attrs) _fieldBytes(4, a),
        for (final c in children) _fieldBytes(5, c),
      ]),
    );

Uint8List _buildManifest({
  String packageName = 'com.example.demo',
  String versionName = '1.2.3',
  int versionCode = 42,
  int? iconId,
  String? iconName,
}) {
  final appAttrs = <Uint8List>[];
  if (iconId != null || iconName != null) {
    appAttrs.add(_xmlAttr(
      'icon',
      ns: _androidNs,
      compiled: _itemRef(id: iconId, name: iconName),
    ));
  }
  return _xmlNode(
    'manifest',
    attrs: [
      _xmlAttr('package', value: packageName),
      _xmlAttr(
        'versionCode',
        ns: _androidNs,
        value: '$versionCode',
        compiled: _fieldBytes(7, _fieldVarint(6, versionCode)),
      ),
      _xmlAttr('versionName', ns: _androidNs, value: versionName),
    ],
    children: [_xmlNode('application', attrs: appAttrs)],
  );
}

Uint8List _configValue({
  required int density,
  String? filePath,
  int? colorArgb8,
  int? refId,
  String? refName,
}) {
  List<int>? item;
  if (filePath != null) {
    item = _fieldBytes(5, _fieldString(1, filePath));
  } else if (colorArgb8 != null) {
    item = _fieldBytes(7, _fieldVarint(9, colorArgb8));
  } else if (refId != null || refName != null) {
    item = _itemRef(id: refId, name: refName);
  }
  return _concat([
    _fieldBytes(1, _fieldVarint(18, density)),
    _fieldBytes(2, _fieldBytes(4, item!)),
  ]);
}

Uint8List _entry(int id, String name, List<Uint8List> values) => _concat([
      _fieldBytes(1, id == 0 ? const [] : _fieldVarint(1, id)),
      _fieldString(2, name),
      for (final v in values) _fieldBytes(6, v),
    ]);

Uint8List _type(int id, String name, List<Uint8List> entries) => _concat([
      _fieldBytes(1, _fieldVarint(1, id)),
      _fieldString(2, name),
      for (final e in entries) _fieldBytes(3, e),
    ]);

Uint8List _resourcesPb(List<Uint8List> types) => _fieldBytes(
      2,
      _concat([
        _fieldBytes(1, _fieldVarint(1, 0x7f)),
        _fieldString(2, 'com.example.demo'),
        for (final t in types) _fieldBytes(3, t),
      ]),
    );

Uint8List _fakePng() => Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0, 0, 0, 0, 0, 0, 0, 0,
    ]);

String _writeAab(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, data) {
    archive.addFile(ArchiveFile(name, data.length, data));
  });
  final encoded = ZipEncoder().encode(archive)!;
  final dir = Directory.systemTemp.createTempSync('aab_inspector_test_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final path = '${dir.path}/test.aab';
  File(path).writeAsBytesSync(encoded);
  return path;
}

void main() {
  test('解析 protobuf manifest 元信息与 resources.pb 图标', () async {
    final png = _fakePng();
    final aab = _writeAab({
      'base/manifest/AndroidManifest.xml': _buildManifest(iconId: 0x7f020001),
      'base/resources.pb': _resourcesPb([
        _type(2, 'mipmap', [
          _entry(1, 'ic_launcher', [
            _configValue(density: 240, filePath: 'res/mipmap-hdpi-v4/ic_launcher.png'),
            _configValue(density: 480, filePath: 'res/mipmap-xxhdpi-v4/ic_launcher.png'),
          ]),
        ]),
      ]),
      'base/res/mipmap-hdpi-v4/ic_launcher.png': png,
      'base/res/mipmap-xxhdpi-v4/ic_launcher.png': png,
    });
    final info = await const AabInspector().inspect(aab);
    expect(info.parseFailed, isFalse);
    expect(info.packageName, 'com.example.demo');
    expect(info.versionName, '1.2.3');
    expect(info.versionCode, 42);
    expect(info.iconBytes, png);
  });

  test('manifest 图标按资源名称引用也能解析', () async {
    final png = _fakePng();
    final aab = _writeAab({
      'base/manifest/AndroidManifest.xml': _buildManifest(
        iconName: 'com.example.demo:mipmap/ic_launcher',
      ),
      'base/resources.pb': _resourcesPb([
        _type(2, 'mipmap', [
          _entry(0, 'ic_launcher', [
            _configValue(density: 480, filePath: 'res/mipmap-xxhdpi-v4/ic_launcher.png'),
          ]),
        ]),
      ]),
      'base/res/mipmap-xxhdpi-v4/ic_launcher.png': png,
    });
    final info = await const AabInspector().inspect(aab);
    expect(info.parseFailed, isFalse);
    expect(info.iconBytes, png);
  });

  test('adaptive-icon XML 取 foreground 位图与 background 颜色', () async {
    final png = _fakePng();
    final adaptiveXml = _xmlNode(
      'adaptive-icon',
      attrs: [_xmlAttr('xmlns', ns: _androidNs)],
      children: [
        _xmlNode('background', attrs: [
          _xmlAttr('drawable', ns: _androidNs, compiled: _itemRef(id: 0x7f030000)),
        ]),
        _xmlNode('foreground', attrs: [
          _xmlAttr('drawable', ns: _androidNs, compiled: _itemRef(id: 0x7f020001)),
        ]),
      ],
    );
    final aab = _writeAab({
      'base/manifest/AndroidManifest.xml': _buildManifest(iconId: 0x7f020000),
      'base/resources.pb': _resourcesPb([
        _type(2, 'mipmap', [
          _entry(0, 'ic_launcher', [
            _configValue(density: 0xfffe, filePath: 'res/mipmap-anydpi-v26/ic_launcher.xml'),
          ]),
          _entry(1, 'ic_launcher_foreground', [
            _configValue(density: 480, filePath: 'res/mipmap-xxhdpi-v4/ic_launcher_foreground.png'),
          ]),
        ]),
        _type(3, 'color', [
          _entry(0, 'ic_launcher_background', [
            _configValue(density: 0, colorArgb8: 0xFF112233),
          ]),
        ]),
      ]),
      'base/res/mipmap-anydpi-v26/ic_launcher.xml': adaptiveXml,
      'base/res/mipmap-xxhdpi-v4/ic_launcher_foreground.png': png,
    });
    final info = await const AabInspector().inspect(aab);
    expect(info.parseFailed, isFalse);
    expect(info.iconBytes, png);
    expect(info.iconBackgroundColor, 0xFF112233);
  });

  test('缺少 resources.pb 时兜底扫描 base/res 图标', () async {
    final png = _fakePng();
    final aab = _writeAab({
      'base/manifest/AndroidManifest.xml': _buildManifest(),
      'base/res/mipmap-xxxhdpi-v4/ic_launcher.png': png,
    });
    final info = await const AabInspector().inspect(aab);
    expect(info.parseFailed, isFalse);
    expect(info.packageName, 'com.example.demo');
    expect(info.iconBytes, png);
  });

  test('非 AAB/损坏 ZIP 置 parseFailed 而不抛异常', () async {
    final dir = Directory.systemTemp.createTempSync('aab_inspector_bad_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bad = File('${dir.path}/bad.aab')..writeAsBytesSync([1, 2, 3]);
    final info = await const AabInspector().inspect(bad.path);
    expect(info.parseFailed, isTrue);
    expect(info.packageName, isNull);
    expect(info.size, 3);
    expect(info.iconBytes, isNull);
  });
}
