import 'market_type.dart';

/// 单个市场的凭证:所属市场 + 启用开关 + 字段值。
///
/// 敏感字段实际存 Keychain,非敏感字段存 JSON,加载时合并到 [fields]。
class MarketCredential {
  const MarketCredential({
    required this.type,
    this.enabled = false,
    this.fields = const {},
  });

  final MarketType type;
  final bool enabled;

  /// key 见 [MarketInfo.fields];值为字符串(明文 + 已合并的敏感值)。
  final Map<String, String> fields;

  MarketInfo get info => type.info;

  /// 启用且必填字段齐全,才可上传。
  bool get isConfigured => enabled && info.isComplete(fields);

  String? value(String key) => fields[key];

  MarketCredential copyWith({
    bool? enabled,
    Map<String, String>? fields,
  }) {
    return MarketCredential(
      type: type,
      enabled: enabled ?? this.enabled,
      fields: fields ?? this.fields,
    );
  }

  factory MarketCredential.empty(MarketType type) =>
      MarketCredential(type: type);

  /// 仅序列化非敏感字段(敏感值走 Keychain,不落 JSON)。
  Map<String, dynamic> toPlainJson() => {
        'enabled': enabled,
        'fields': {
          for (final k in info.plainKeys)
            if (fields[k] != null) k: fields[k],
        },
      };
}
