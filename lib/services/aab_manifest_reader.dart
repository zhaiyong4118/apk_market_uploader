import 'dart:convert';
import 'dart:typed_data';

/// AAB 中由 aapt2 proto 格式编码的 XML 节点(`aapt.pb.XmlNode`)。
///
/// `base/manifest/AndroidManifest.xml` 与资源 XML 均为此格式,而非 APK 的二进制 AXML。
class ProtoXmlNode {
  const ProtoXmlNode({
    required this.name,
    this.namespaceUri = '',
    this.attributes = const [],
    this.children = const [],
  });

  final String name;
  final String namespaceUri;
  final List<ProtoXmlAttribute> attributes;
  final List<ProtoXmlNode> children;

  ProtoXmlAttribute? attribute(String name) {
    for (final a in attributes) {
      if (a.name == name) return a;
    }
    return null;
  }

  /// 深度优先查找首个指定标签名的子孙节点(含自身)。
  ProtoXmlNode? findFirst(String tag) {
    if (name == tag) return this;
    for (final c in children) {
      final hit = c.findFirst(tag);
      if (hit != null) return hit;
    }
    return null;
  }
}

class ProtoXmlAttribute {
  const ProtoXmlAttribute({
    required this.name,
    this.namespaceUri = '',
    this.value = '',
    this.compiled,
  });

  final String name;
  final String namespaceUri;
  final String value;

  /// aapt2 编译后的值(`compiled_item`)。
  final ProtoItem? compiled;
}

/// `aapt.pb.Reference`:按资源 ID 或名称引用资源。
class ProtoReference {
  const ProtoReference({this.id, this.name});

  final int? id;
  final String? name;
}

/// `aapt.pb.FileReference`:资源文件在模块内的路径(如 `res/mipmap-xxhdpi-v4/ic_launcher.png`)。
class ProtoFileReference {
  const ProtoFileReference({required this.path, this.type = 0});

  final String path;
  final int type;
}

/// `aapt.pb.Item`:oneof 值,仅保留解析包体所需类型。
class ProtoItem {
  const ProtoItem({this.ref, this.str, this.file, this.intValue, this.color});

  final ProtoReference? ref;
  final String? str;
  final ProtoFileReference? file;

  /// 整数值(Primitive.int_decimal_value / int_hexadecimal_value)。
  final int? intValue;

  /// 颜色值(ARGB)。
  final int? color;
}

/// 解析后的 AAB `base/manifest/AndroidManifest.xml`。
class AabManifest {
  const AabManifest({
    this.packageName,
    this.versionCode,
    this.versionName,
    this.icon,
  });

  final String? packageName;
  final int? versionCode;
  final String? versionName;

  /// `<application android:icon>` 的编译值(通常为资源引用)。
  final ProtoItem? icon;
}

/// 解析 AAB 的 protobuf manifest;失败抛出 [FormatException]。
AabManifest parseAabManifest(Uint8List bytes) {
  final root = parseProtoXml(bytes);
  if (root == null || root.name != 'manifest') {
    throw const FormatException('AAB manifest 中未找到 <manifest> 节点');
  }
  final packageAttr = root.attribute('package');
  final versionCodeAttr = root.attribute('versionCode');
  final versionNameAttr = root.attribute('versionName');
  ProtoItem? icon;
  for (final child in root.children) {
    if (child.name != 'application') continue;
    final attr = child.attribute('icon');
    if (attr != null && attr.compiled != null) {
      icon = attr.compiled;
    } else if (attr != null && attr.value.isNotEmpty) {
      icon = ProtoItem(str: attr.value);
    }
    break;
  }
  final packageName = packageAttr?.value;
  final versionName = versionNameAttr?.value;
  return AabManifest(
    packageName: packageName == null || packageName.isEmpty ? null : packageName,
    versionCode:
        versionCodeAttr?.compiled?.intValue ??
        int.tryParse(versionCodeAttr?.value.trim() ?? ''),
    versionName:
        versionName != null && versionName.isNotEmpty
            ? versionName
            : versionNameAttr?.compiled?.str,
    icon: icon,
  );
}

/// 解析 proto XML 根节点(`aapt.pb.XmlNode`);文本节点或空文件返回 null。
ProtoXmlNode? parseProtoXml(Uint8List bytes) {
  for (final f in protoFields(bytes)) {
    if (f.number == 1 && f.bytes != null) {
      return _parseElement(f.bytes!);
    }
  }
  return null;
}

/// 文本节点返回 null。
ProtoXmlNode? _parseNode(Uint8List bytes) {
  for (final f in protoFields(bytes)) {
    if (f.number == 1 && f.bytes != null) {
      return _parseElement(f.bytes!);
    }
  }
  return null;
}

ProtoXmlNode _parseElement(Uint8List bytes) {
  var name = '';
  var namespaceUri = '';
  final attributes = <ProtoXmlAttribute>[];
  final children = <ProtoXmlNode>[];
  for (final f in protoFields(bytes)) {
    switch (f.number) {
      case 2:
        namespaceUri = _utf8(f.bytes);
      case 3:
        name = _utf8(f.bytes);
      case 4:
        if (f.bytes != null) attributes.add(_parseAttribute(f.bytes!));
      case 5:
        if (f.bytes != null) {
          final child = _parseNode(f.bytes!);
          if (child != null) children.add(child);
        }
    }
  }
  return ProtoXmlNode(
    name: name,
    namespaceUri: namespaceUri,
    attributes: attributes,
    children: children,
  );
}

ProtoXmlAttribute _parseAttribute(Uint8List bytes) {
  var namespaceUri = '';
  var name = '';
  var value = '';
  ProtoItem? compiled;
  for (final f in protoFields(bytes)) {
    switch (f.number) {
      case 1:
        namespaceUri = _utf8(f.bytes);
      case 2:
        name = _utf8(f.bytes);
      case 3:
        value = _utf8(f.bytes);
      case 6:
        if (f.bytes != null) compiled = _parseItem(f.bytes!);
    }
  }
  return ProtoXmlAttribute(
    name: name,
    namespaceUri: namespaceUri,
    value: value,
    compiled: compiled,
  );
}

ProtoItem? _parseItem(Uint8List bytes) {
  ProtoReference? ref;
  String? str;
  ProtoFileReference? file;
  int? intValue;
  int? color;
  for (final f in protoFields(bytes)) {
    switch (f.number) {
      case 1:
        if (f.bytes != null) ref = _parseReference(f.bytes!);
      case 2:
      case 3:
      case 4:
        if (f.bytes != null) str ??= _valueString(f.bytes!);
      case 5:
        if (f.bytes != null) file = _parseFileReference(f.bytes!);
      case 7:
        if (f.bytes != null) {
          for (final p in _parsePrimitive(f.bytes!)) {
            if (p.color != null) color = p.color;
            if (p.intValue != null) intValue = p.intValue;
          }
        }
    }
  }
  if (ref == null && str == null && file == null && intValue == null && color == null) {
    return null;
  }
  return ProtoItem(
    ref: ref,
    str: str,
    file: file,
    intValue: intValue,
    color: color,
  );
}

ProtoReference? _parseReference(Uint8List bytes) {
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
  return ProtoReference(id: id, name: name);
}

ProtoFileReference? _parseFileReference(Uint8List bytes) {
  var path = '';
  var type = 0;
  for (final f in protoFields(bytes)) {
    switch (f.number) {
      case 1:
        path = _utf8(f.bytes);
      case 2:
        if (f.wireType == 0) type = f.varint;
    }
  }
  if (path.isEmpty) return null;
  return ProtoFileReference(path: path, type: type);
}

List<ProtoItem> _parsePrimitive(Uint8List bytes) {
  final out = <ProtoItem>[];
  for (final f in protoFields(bytes)) {
    if (f.wireType != 0) continue;
    final v = f.varint;
    switch (f.number) {
      case 6:
      case 7:
        out.add(ProtoItem(intValue: v));
      case 9:
        out.add(ProtoItem(color: v & 0xFFFFFFFF));
      case 10:
        out.add(ProtoItem(color: 0xFF000000 | (v & 0xFFFFFF)));
      case 11:
        final a = (v >> 12) & 0xF;
        final r = (v >> 8) & 0xF;
        final g = (v >> 4) & 0xF;
        final b = v & 0xF;
        out.add(ProtoItem(
          color: (a << 28) | (a << 24) | (r << 20) | (r << 16) | (g << 12) | (g << 8) | (b << 4) | b,
        ));
      case 12:
        final r = (v >> 8) & 0xF;
        final g = (v >> 4) & 0xF;
        final b = v & 0xF;
        out.add(ProtoItem(
          color: 0xFF000000 | (r << 20) | (r << 16) | (g << 12) | (g << 8) | (b << 4) | b,
        ));
    }
  }
  return out;
}

String _valueString(Uint8List bytes) {
  for (final f in protoFields(bytes)) {
    if (f.number == 1) return _utf8(f.bytes);
  }
  return '';
}

String _utf8(Uint8List? bytes) =>
    bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);

/// protobuf 编码字段。
class ProtoField {
  const ProtoField({
    required this.number,
    required this.wireType,
    this.varint = 0,
    this.bytes,
  });

  final int number;

  /// 0 = varint, 1 = fixed64, 2 = length-delimited, 5 = fixed32。
  final int wireType;
  final int varint;
  final Uint8List? bytes;
}

/// 极简 protobuf wire format 遍历器(仅跳过未知字段,不依赖 protoc 生成代码)。
Iterable<ProtoField> protoFields(Uint8List data) sync* {
  var pos = 0;
  int readVarint() {
    var result = 0;
    var shift = 0;
    while (true) {
      if (pos >= data.length) throw const FormatException('protobuf 数据截断');
      final b = data[pos++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('protobuf varint 过长');
    }
  }

  while (pos < data.length) {
    final tag = readVarint();
    final number = tag >> 3;
    final wireType = tag & 0x07;
    switch (wireType) {
      case 0:
        yield ProtoField(number: number, wireType: 0, varint: readVarint());
      case 1:
        if (pos + 8 > data.length) throw const FormatException('protobuf 数据截断');
        pos += 8;
        yield ProtoField(number: number, wireType: 1);
      case 2:
        final len = readVarint();
        if (len < 0 || pos + len > data.length) {
          throw const FormatException('protobuf 数据截断');
        }
        final bytes = Uint8List.sublistView(data, pos, pos + len);
        pos += len;
        yield ProtoField(number: number, wireType: 2, bytes: bytes);
      case 5:
        if (pos + 4 > data.length) throw const FormatException('protobuf 数据截断');
        pos += 4;
        yield ProtoField(number: number, wireType: 5);
      default:
        throw FormatException('protobuf 不支持的 wire type: $wireType');
    }
  }
}
