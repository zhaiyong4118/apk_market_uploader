import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import 'arsc_resolver.dart';
import 'axml_reader.dart';

/// 解析出的 APK 图标。
class ApkIcon {
  const ApkIcon({required this.bytes, this.backgroundColor});

  /// 图标前景/主体图片数据(PNG/JPEG/WebP)。
  final Uint8List bytes;

  /// 自适应图标的背景色(ARGB,无则为 null)。
  final int? backgroundColor;
}

/// 从 APK 中提取 launcher 图标:解析 resources.arsc 按 `android:icon` 引用取图。
///
/// 兼容普通位图图标与 adaptive-icon(XML)图标,失败时回退到按文件名扫描常见图标。
class ApkIconExtractor {
  const ApkIconExtractor();

  /// 提取图标;失败或不支持返回 null(不抛异常)。
  Future<ApkIcon?> extract(
    String apkPath, {
    int? iconRef,
    String? iconPath,
  }) async {
    final input = InputFileStream(apkPath);
    try {
      final archive = ZipDecoder().decodeBuffer(input);
      return _extract(archive, iconRef: iconRef, iconPath: iconPath);
    } catch (_) {
      return null;
    } finally {
      input.close();
    }
  }

  ApkIcon? _extract(
    Archive archive, {
    int? iconRef,
    String? iconPath,
  }) {
    ArscResolver? arsc;
    final arscEntry = archive.findFile('resources.arsc');
    if (arscEntry != null) {
      final data = _bytesOf(arscEntry);
      if (data != null) {
        try {
          arsc = ArscResolver(data);
        } catch (_) {
          arsc = null;
        }
      }
    }

    final direct = <ResolvedResource>[];
    if (iconPath != null && iconPath.isNotEmpty) {
      direct.add(ResolvedResource(path: iconPath, density: 0));
    }
    if (iconRef != null && arsc != null) {
      direct.addAll(arsc.resolvePaths(iconRef));
    }

    // 1. 优先取位图候选(按最高密度)。
    final raster = _pickRaster(direct);
    if (raster != null) {
      final bytes = _readValidImage(archive, raster.path);
      if (bytes != null) return ApkIcon(bytes: bytes);
    }

    // 2. 自适应图标 XML:取 foreground 位图,background 颜色作为底色。
    final xmlPath = direct
        .map((e) => e.path)
        .firstWhere((p) => p.toLowerCase().endsWith('.xml'), orElse: () => '');
    if (xmlPath.isNotEmpty && arsc != null) {
      final adaptive = _extractAdaptive(archive, arsc, xmlPath);
      if (adaptive != null) return adaptive;
    }

    // 3. 兜底:按文件名扫描 res/ 下常见图标位图。
    final guessed = _guessRaster(archive);
    if (guessed != null) return ApkIcon(bytes: guessed);
    return null;
  }

  ApkIcon? _extractAdaptive(
    Archive archive,
    ArscResolver arsc,
    String xmlPath,
  ) {
    final xmlBytes = _entryBytes(archive, xmlPath);
    if (xmlBytes == null) return null;
    final AxmlAttr? fg;
    final AxmlAttr? bg;
    try {
      final reader = AxmlReader(xmlBytes);
      fg = reader.findAttr('foreground', 'drawable');
      bg = reader.findAttr('background', 'drawable');
    } catch (_) {
      return null;
    }
    if (fg == null) return null;
    Uint8List? fgBytes;
    if (fg.isReference) {
      final candidates = arsc.resolvePaths(fg.data);
      final best = _pickRaster(candidates);
      if (best != null) fgBytes = _readValidImage(archive, best.path);
    } else if (fg.string != null) {
      fgBytes = _readValidImage(archive, fg.string!);
    }
    if (fgBytes == null) return null;

    int? bgColor;
    if (bg != null && bg.isReference) {
      bgColor = arsc.resolveColor(bg.data);
    }
    return ApkIcon(bytes: fgBytes, backgroundColor: bgColor);
  }

  /// 按密度从高到低选位图路径(忽略 XML 与 anydpi)。
  ResolvedResource? _pickRaster(List<ResolvedResource> candidates) {
    ResolvedResource? best;
    for (final c in candidates) {
      final lower = c.path.toLowerCase();
      if (!(lower.endsWith('.png') ||
          lower.endsWith('.webp') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg'))) {
        continue;
      }
      // anydpi(0xfffe) 通常是 XML 的占位密度,不参与位图选择。
      final density = c.density == 0xfffe ? 0 : c.density;
      if (best == null || density > _densityOf(best)) {
        best = ResolvedResource(path: c.path, density: density);
      }
    }
    return best;
  }

  int _densityOf(ResolvedResource r) => r.density == 0xfffe ? 0 : r.density;

  Uint8List? _readValidImage(Archive archive, String path) {
    final bytes = _entryBytes(archive, path);
    if (bytes == null || !_isImage(bytes)) return null;
    return bytes;
  }

  /// 无 arsc 或解析失败时的兜底:扫描常见 launcher 图标文件。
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
      if (!name.startsWith('res/')) continue;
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
    if (bytes == null || !_isImage(bytes)) return null;
    return bytes;
  }

  Uint8List? _entryBytes(Archive archive, String path) {
    final entry = archive.findFile(path);
    if (entry == null) return null;
    return _bytesOf(entry);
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

  bool _isImage(Uint8List b) {
    if (b.length < 12) return false;
    // PNG
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return true;
    }
    // JPEG
    if (b[0] == 0xFF && b[1] == 0xD8) return true;
    // WebP (RIFF....WEBP)
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return true;
    }
    // GIF
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return true;
    return false;
  }
}
