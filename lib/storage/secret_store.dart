import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/market_type.dart';

/// 敏感凭证字段的 macOS Keychain 存储。
///
/// key 规则:`secret:<packageName>:<market>:<fieldKey>`,与 JSON 明文分离。
class SecretStore {
  SecretStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              // macOS App Sandbox 下使用 data-protection keychain 会因缺少
              // keychain-access-groups  entitlement 报 -34018,导致写入失败。
              // 关闭后走传统 Security 框架,沙箱内无需额外 entitlement。
              mOptions: MacOsOptions(useDataProtectionKeyChain: false),
            );

  final FlutterSecureStorage _storage;

  static String _key(String packageName, MarketType market, String fieldKey) =>
      'secret:$packageName:${market.storageKey}:$fieldKey';

  Future<void> write(
    String packageName,
    MarketType market,
    String fieldKey,
    String value,
  ) async {
    if (value.isEmpty) {
      await _storage.delete(key: _key(packageName, market, fieldKey));
      return;
    }
    await _storage.write(
      key: _key(packageName, market, fieldKey),
      value: value,
    );
  }

  Future<String?> read(
    String packageName,
    MarketType market,
    String fieldKey,
  ) {
    return _storage.read(key: _key(packageName, market, fieldKey));
  }

  /// 读取某包名下某市场的全部敏感字段。
  Future<Map<String, String>> readAll(
    String packageName,
    MarketType market,
  ) async {
    final out = <String, String>{};
    for (final k in market.info.secretKeys) {
      final v = await read(packageName, market, k);
      if (v != null && v.isNotEmpty) out[k] = v;
    }
    return out;
  }

  /// 删除某市场的全部敏感字段(移除市场配置时)。
  Future<void> deleteMarket(String packageName, MarketType market) async {
    for (final k in market.info.secretKeys) {
      await _storage.delete(key: _key(packageName, market, k));
    }
  }

  /// 删除整个包名的全部敏感字段(删除 profile 时)。
  Future<void> deleteProfile(String packageName) async {
    for (final m in kAllMarkets) {
      await deleteMarket(packageName, m);
    }
  }
}
