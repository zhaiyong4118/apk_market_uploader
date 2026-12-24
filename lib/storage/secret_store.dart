import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/market_type.dart';

/// 敏感凭证字段存储。
///
/// 说明:macOS App Sandbox 下若未用真实开发者身份签名,Keychain 会直接报
/// -34018(A required entitlement isn't present),连 debug 运行都无法写入。
/// 本项目为内部工具,改为把敏感字段落在沙盒 support 目录的独立文件里,
/// 与明文配置(app_profiles.json)分离存放。若后续正式签名,可切回
/// flutter_secure_storage(Keychain)。
class SecretStore {
  SecretStore();

  static const _fileName = 'market_credentials.json';

  Map<String, dynamic>? _cache;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<Map<String, dynamic>> _load() async {
    final cached = _cache;
    if (cached != null) return cached;
    final f = await _file();
    if (!await f.exists()) return _cache = <String, dynamic>{};
    try {
      final raw = jsonDecode(await f.readAsString());
      return _cache = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
    } catch (_) {
      return _cache = <String, dynamic>{};
    }
  }

  Future<void> _flush() async {
    final f = await _file();
    await f.writeAsString(jsonEncode(_cache ?? const {}));
  }

  static String _bucketKey(String packageName, MarketType market) =>
      '$packageName::${market.storageKey}';

  Future<void> write(
    String packageName,
    MarketType market,
    String fieldKey,
    String value,
  ) async {
    final data = await _load();
    final bk = _bucketKey(packageName, market);
    final bucket = <String, String>{
      ...?((data[bk] as Map?)?.map((k, v) => MapEntry('$k', '$v'))),
    };
    if (value.isEmpty) {
      bucket.remove(fieldKey);
    } else {
      bucket[fieldKey] = value;
    }
    data[bk] = bucket;
    await _flush();
  }

  Future<String?> read(
    String packageName,
    MarketType market,
    String fieldKey,
  ) async {
    final data = await _load();
    final bucket = data[_bucketKey(packageName, market)];
    if (bucket is Map) return bucket[fieldKey]?.toString();
    return null;
  }

  /// 读取某包名下某市场的全部敏感字段。
  Future<Map<String, String>> readAll(
    String packageName,
    MarketType market,
  ) async {
    final data = await _load();
    final bucket = data[_bucketKey(packageName, market)];
    final out = <String, String>{};
    if (bucket is Map) {
      for (final k in market.info.secretKeys) {
        final v = bucket[k]?.toString();
        if (v != null && v.isNotEmpty) out[k] = v;
      }
    }
    return out;
  }

  /// 删除某市场的全部敏感字段(移除市场配置时)。
  Future<void> deleteMarket(String packageName, MarketType market) async {
    final data = await _load();
    data.remove(_bucketKey(packageName, market));
    await _flush();
  }

  /// 删除整个包名的全部敏感字段(删除 profile 时)。
  Future<void> deleteProfile(String packageName) async {
    final data = await _load();
    final prefix = '$packageName::';
    data.removeWhere((k, _) => k.startsWith(prefix));
    await _flush();
  }
}
