/// 解析/选择的 APK 元信息。
class ApkInfo {
  const ApkInfo({
    required this.filePath,
    required this.fileName,
    required this.size,
    this.packageName,
    this.versionCode,
    this.versionName,
    this.md5,
    this.sha256,
    this.parseFailed = false,
  });

  final String filePath;
  final String fileName;

  /// 字节数。
  final int size;

  final String? packageName;
  final int? versionCode;
  final String? versionName;

  /// 缓存的摘要(上传前计算)。
  final String? md5;
  final String? sha256;

  /// AXML 解析是否失败(失败时 UI 手填兜底)。
  final bool parseFailed;

  ApkInfo copyWith({
    String? packageName,
    int? versionCode,
    String? versionName,
    String? md5,
    String? sha256,
    bool? parseFailed,
  }) {
    return ApkInfo(
      filePath: filePath,
      fileName: fileName,
      size: size,
      packageName: packageName ?? this.packageName,
      versionCode: versionCode ?? this.versionCode,
      versionName: versionName ?? this.versionName,
      md5: md5 ?? this.md5,
      sha256: sha256 ?? this.sha256,
      parseFailed: parseFailed ?? this.parseFailed,
    );
  }

  String get displaySize {
    const kb = 1024;
    const mb = kb * 1024;
    if (size >= mb) return '${(size / mb).toStringAsFixed(2)} MB';
    if (size >= kb) return '${(size / kb).toStringAsFixed(1)} KB';
    return '$size B';
  }
}
