import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';
import 'secret_store.dart';

/// 配置的 JSON 持久化(明文) + 敏感字段(独立文件)聚合仓库。
class ProfileRepository {
  /// [baseDir] 仅用于测试注入,生产环境走 [getApplicationSupportDirectory]。
  ProfileRepository(this._secrets, {this.baseDir});

  final SecretStore _secrets;
  final Directory? baseDir;

  static const _fileName = 'app_profiles.json';

  Future<File> _file() async {
    final dir = baseDir ?? await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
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
    for (final p in profiles) {
      for (final entry in p.markets.entries) {
        final type = entry.key;
        final cred = entry.value;
        await _secrets.writeAll(p.packageName, type, {
          for (final k in type.info.secretKeys) k: cred.fields[k] ?? '',
        });
      }
    }
    final file = await _file();
    final data = profiles.map((p) => p.toPlainJson()).toList();
    await file.writeAsString(jsonEncode(data));
  }

  /// 写入单个配置(同名覆盖)。覆盖时清理旧配置中已被移除的市场敏感字段。
  Future<void> upsertProfile(AppProfile profile) async {
    final all = await loadAll();
    final old = all.where((p) => p.packageName == profile.packageName);
    for (final p in old) {
      for (final m in p.markets.keys) {
        if (!profile.markets.containsKey(m)) {
          await _secrets.deleteMarket(profile.packageName, m);
        }
      }
    }
    final next = all
        .where((p) => p.packageName != profile.packageName)
        .toList()
      ..add(profile);
    await saveAll(next);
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
