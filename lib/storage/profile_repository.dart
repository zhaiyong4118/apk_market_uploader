import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import 'secret_store.dart';

/// 配置的 JSON 持久化(明文) + 敏感字段(Keychain)聚合仓库。
class ProfileRepository {
  ProfileRepository(this._secrets);

  final SecretStore _secrets;

  static const _fileName = 'app_profiles.json';

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<List<AppProfile>> loadAll() async {
    final file = await _file();
    if (!await file.exists()) return [];
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return [];
      final profiles = <AppProfile>[];
      for (final item in raw) {
        if (item is! Map) continue;
        profiles.add(await _decodeProfile(Map<String, dynamic>.from(item)));
      }
      return profiles;
    } catch (_) {
      return [];
    }
  }

  Future<AppProfile> _decodeProfile(Map<String, dynamic> json) async {
    final packageName = json['packageName'] as String? ?? '';
    final markets = <MarketType, MarketCredential>{};
    final marketsJson = json['markets'];
    if (marketsJson is Map) {
      for (final entry in marketsJson.entries) {
        final type = _marketFromKey(entry.key as String);
        if (type == null) continue;
        final mc = Map<String, dynamic>.from(entry.value as Map);
        final plainFields =
            (mc['fields'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ??
                <String, String>{};
        final secretFields = await _secrets.readAll(packageName, type);
        markets[type] = MarketCredential(
          type: type,
          enabled: mc['enabled'] as bool? ?? false,
          fields: {...plainFields, ...secretFields},
        );
      }
    }
    return AppProfile(
      packageName: packageName,
      displayName: json['displayName'] as String? ?? '',
      markets: markets,
    );
  }

  Future<void> saveAll(List<AppProfile> profiles) async {
    // 先持久化敏感字段,再写 JSON(明文)。
    final keepPackages = profiles.map((p) => p.packageName).toSet();
    for (final p in profiles) {
      for (final type in kAllMarkets) {
        final cred = p.credential(type);
        for (final k in type.info.secretKeys) {
          await _secrets.write(
            p.packageName,
            type,
            k,
            cred.fields[k]?.trim() ?? '',
          );
        }
      }
    }
    final file = await _file();
    final data = profiles.map((p) => p.toPlainJson()).toList();
    await file.writeAsString(jsonEncode(data));
    // 说明:被删除 profile 的 Keychain 残留在 removeProfile 中显式清理。
    assert(keepPackages.isNotEmpty || profiles.isEmpty);
  }

  Future<void> removeProfile(AppProfile profile) async {
    await _secrets.deleteProfile(profile.packageName);
    final all = await loadAll();
    final remaining =
        all.where((p) => p.packageName != profile.packageName).toList();
    // 直接写文件(避免再次把已删 profile 的密钥写回)。
    final file = await _file();
    final data = remaining.map((p) => p.toPlainJson()).toList();
    await file.writeAsString(jsonEncode(data));
  }

  MarketType? _marketFromKey(String key) {
    for (final m in kAllMarkets) {
      if (m.storageKey == key) return m;
    }
    return null;
  }
}
