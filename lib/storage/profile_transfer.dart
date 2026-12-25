import 'dart:convert';

import '../models/app_profile.dart';
import '../models/market_credential.dart';
import '../models/market_type.dart';

/// 单个应用配置的 JSON 导入/导出。
///
/// 每次只处理一个包名的配置；导出内容包含各市场全部凭证字段
/// (含敏感字段),便于跨机器迁移。文件为明文,请妥善保管。
class ProfileTransfer {
  const ProfileTransfer._();

  static const formatVersion = 1;

  static final _pkgPattern = RegExp(r'^[A-Za-z][\w.]*$');

  static String encode(AppProfile profile) {
    final markets = <String, dynamic>{};
    for (final m in kAllMarkets) {
      final cred = profile.markets[m];
      if (cred == null) continue;
      final fields = <String, String>{};
      for (final f in m.info.fields) {
        final v = cred.fields[f.key];
        if (v != null && v.isNotEmpty) fields[f.key] = v;
      }
      markets[m.storageKey] = {'fields': fields};
    }
    return const JsonEncoder.withIndent('  ').convert({
      'version': formatVersion,
      'profile': {
        'packageName': profile.packageName,
        'displayName': profile.displayName,
        'markets': markets,
      },
    });
  }

  /// 解析导出文件；格式不合法或缺少包名时抛 [FormatException]。
  /// 未知市场/未知字段会被忽略,避免脏数据进入配置。
  static AppProfile decode(String text) {
    final Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException {
      throw const FormatException('不是合法的 JSON 文件');
    }
    if (raw is! Map) throw const FormatException('JSON 顶层应为对象');
    final profileJson = raw['profile'];
    if (profileJson is! Map) throw const FormatException('缺少 profile 节点');

    final packageName = '${profileJson['packageName'] ?? ''}'.trim();
    if (packageName.isEmpty) throw const FormatException('缺少包名 packageName');
    if (!_pkgPattern.hasMatch(packageName)) {
      throw FormatException('包名格式不合法: $packageName');
    }

    final markets = <MarketType, MarketCredential>{};
    final marketsJson = profileJson['markets'];
    if (marketsJson is Map) {
      for (final m in kAllMarkets) {
        final entry = marketsJson[m.storageKey];
        if (entry is! Map) continue;
        final fieldsJson = entry['fields'];
        if (fieldsJson is! Map) continue;
        final fields = <String, String>{};
        for (final f in m.info.fields) {
          final v = fieldsJson[f.key];
          if (v == null) continue;
          final s = '$v'.trim();
          if (s.isNotEmpty) fields[f.key] = s;
        }
        if (fields.isNotEmpty) {
          markets[m] = MarketCredential(type: m, fields: fields);
        }
      }
    }

    return AppProfile(
      packageName: packageName,
      displayName: '${profileJson['displayName'] ?? ''}'.trim(),
      markets: markets,
    );
  }
}
