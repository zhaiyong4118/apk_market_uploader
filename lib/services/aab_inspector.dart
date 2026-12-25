import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import '../models/apk_info.dart';
import 'aab_manifest_reader.dart';
import 'aab_resource_table.dart';
import 'apk_icon_extractor.dart';
import 'arsc_resolver.dart';

/// AAB 包体检查:解析 protobuf manifest 元信息 + 应用图标。
///
/// AAB 内 `base/manifest/AndroidManifest.xml` 与资源 XML 为 aapt2 proto 编码(XmlNode),
/// 资源表为 `base/resources.pb`(ResourceTable proto),与 APK 的 AXML / `resources.arsc` 不同。
class AabInspector {
  const AabInspector();

  /// 打开 AAB(zip),解析包名/版本与 launcher 图标,返回基础信息。
  ///
  /// 解析失败不抛异常,置 [ApkInfo.parseFailed]=true;文件不可读时仍会抛出 I/O 异常。
  Future<ApkInfo> inspect(String path) async {
    final size = await File(path).length();
    final fileName = path.split(Platform.pathSeparator).last;
    String? packageName;
    String? versionName;
    int? versionCode;
    Uint8List? iconBytes;
    int? iconBackgroundColor;
    var parseFailed = false;
    InputFileStream? input;
    try {
      input = InputFileStream(path);
      final archive = ZipDecoder().decodeBuffer(input);
      final manifest = parseAabManifest(
        _requireEntry(archive, 'base/manifest/AndroidManifest.xml'),
      );
      packageName = manifest.packageName;
      versionName = manifest.versionName;
      versionCode = manifest.versionCode;
      try {
        final icon = _extractIcon(archive, manifest.icon);
        iconBytes = icon?.bytes;
        iconBackgroundColor = icon?.backgroundColor;
      } catch (_) {
        // 图标解析失败不影响主流程
      }
    } catch (_) {
      parseFailed = true;
    } finally {
      input?.close();
    }
    return ApkInfo(
      filePath: path,
      fileName: fileName,
      size: size,
      packageName: packageName,
      versionName: versionName,
      versionCode: versionCode,
      parseFailed: parseFailed,
      iconBytes: iconBytes,
      iconBackgroundColor: iconBackgroundColor,
    );
  }

  ApkIcon? _extractIcon(Archive archive, ProtoItem? iconItem) {
    final table = _readResourceTable(archive);
    final direct = <ResolvedResource>[];
    final directPath = iconItem?.file?.path ?? iconItem?.str;
    if (directPath != null && directPath.isNotEmpty) {
      direct.add(ResolvedResource(path: directPath, density: 0));
    }
    final ref = iconItem?.ref;
    if (ref != null && table != null) {
      direct.addAll(table.resolveFiles(id: ref.id, name: ref.name));
    }

    // 1. 优先取位图候选(按最高密度)。
    final raster = pickRasterResource(direct);
    if (raster != null) {
      final bytes = _readImage(archive, raster.path);
      if (bytes != null) return ApkIcon(bytes: bytes);
    }

    // 2. 自适应图标 XML(proto XmlNode):取 foreground 位图,background 颜色作为底色。
    final xmlPath = direct
        .map((e) => e.path)
        .firstWhere((p) => p.toLowerCase().endsWith('.xml'), orElse: () => '');
    if (xmlPath.isNotEmpty && table != null) {
      final adaptive = _extractAdaptive(archive, table, xmlPath);
      if (adaptive != null) return adaptive;
    }

    // 3. 兜底:按文件名扫描 base/res/ 下常见图标位图。
    final guessed = _guessRaster(archive);
    if (guessed != null) return ApkIcon(bytes: guessed);
    return null;
  }

  ApkIcon? _extractAdaptive(
    Archive archive,
    AabResourceTable table,
    String xmlPath,
  ) {
    final bytes = _entryBytes(archive, xmlPath);
    if (bytes == null) return null;
    final ProtoXmlNode? root;
    try {
      root = parseProtoXml(bytes);
    } catch (_) {
      return null;
    }
    if (root == null) return null;
    final fgItem = root.findFirst('foreground')?.attribute('drawable')?.compiled;
    if (fgItem == null) return null;
    Uint8List? fgBytes;
    final fgRef = fgItem.ref;
    if (fgRef != null && (fgRef.id != null || fgRef.name != null)) {
      final candidates = table.resolveFiles(id: fgRef.id, name: fgRef.name);
      final best = pickRasterResource(candidates);
      if (best != null) fgBytes = _readImage(archive, best.path);
    } else if (fgItem.file != null) {
      fgBytes = _readImage(archive, fgItem.file!.path);
    } else if (fgItem.str != null) {
      fgBytes = _readImage(archive, fgItem.str!);
    }
    if (fgBytes == null) return null;

    int? bgColor;
    final bgItem = root.findFirst('background')?.attribute('drawable')?.compiled;
    if (bgItem != null) {
      final bgRef = bgItem.ref;
      if (bgRef != null && (bgRef.id != null || bgRef.name != null)) {
        bgColor = table.resolveColor(id: bgRef.id, name: bgRef.name);
      }
      bgColor ??= bgItem.color;
    }
    return ApkIcon(bytes: fgBytes, backgroundColor: bgColor);
  }

  AabResourceTable? _readResourceTable(Archive archive) {
    final entry = archive.findFile('base/resources.pb');
    if (entry == null) return null;
    final data = _bytesOf(entry);
    if (data == null) return null;
    try {
      return AabResourceTable(data);
    } catch (_) {
      return null;
    }
  }

  /// 无资源表或解析失败时的兜底:扫描 base/res/ 下常见 launcher 图标文件。
  Uint8List? _guessRaster(Archive archive) {
    final reg = RegExp(
      r'(^|/)(ic_launcher|ic_launch|app_icon|ic_app|launcher_icon)([-_.][^/]*)?\.(png|webp|jpe?g)$',
      caseSensitive: false,
    );
    ArchiveFile? best;
    var bestScore = -1;
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final name = f.name;
      if (!name.startsWith('base/res/')) continue;
      if (!reg.hasMatch(name)) continue;
      if (name.toLowerCase().contains('foreground')) continue;
      final score = f.size;
      if (score > bestScore) {
        best = f;
        bestScore = score;
      }
    }
    if (best == null) return null;
    final bytes = _bytesOf(best);
    if (bytes == null || !isImageBytes(bytes)) return null;
    return bytes;
  }

  Uint8List _requireEntry(Archive archive, String name) {
    final entry = archive.findFile(name);
    final data = entry == null ? null : _bytesOf(entry);
    if (data == null || data.isEmpty) {
      throw FormatException('AAB 内缺少 $name');
    }
    return data;
  }

  Uint8List? _entryBytes(Archive archive, String path) {
    final entry = _findEntry(archive, path);
    return entry == null ? null : _bytesOf(entry);
  }

  Uint8List? _readImage(Archive archive, String path) {
    final bytes = _entryBytes(archive, path);
    if (bytes == null || !isImageBytes(bytes)) return null;
    return bytes;
  }

  /// 资源路径相对模块根(如 `res/...`),ZIP 内实际位于 `base/` 前缀下。
  ArchiveFile? _findEntry(Archive archive, String path) {
    var clean = path;
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    final inBase = clean.startsWith('base/') ? clean : 'base/$clean';
    return archive.findFile(inBase) ?? archive.findFile(clean);
  }

  Uint8List? _bytesOf(ArchiveFile entry) {
    try {
      final data = entry.content;
      if (data is Uint8List) return data;
      if (data is List<int>) return Uint8List.fromList(data);
    } catch (_) {
      return null;
    }
    return null;
  }
}
