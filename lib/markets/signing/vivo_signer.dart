import 'dart:convert';

import 'package:crypto/crypto.dart';

/// vivo 开放平台签名:HMAC-SHA256,十六进制小写。
///
/// 规则:公共参数 + 业务参数按 key 的 ascii 升序排列,以 `key=value`
/// 形式用 `&` 拼接(doc 327 示例:
/// `access_key=xxx&format=json&method=app.query.details&packageName=...`),
/// 再以 access_secret 做 HmacSHA256。`sign` 自身不参与签名,上传文件接口
/// 需剔除二进制字段 `file` 后再签名。
class VivoSigner {
  const VivoSigner();

  String sign(Map<String, dynamic> params, String accessSecret) {
    final keys = params.keys.toList()..sort();
    final buffer = StringBuffer();
    for (final k in keys) {
      final v = params[k];
      if (v == null || k == 'sign') continue;
      if (buffer.isNotEmpty) buffer.write('&');
      buffer.write('$k=$v');
    }
    final hmac = Hmac(sha256, utf8.encode(accessSecret));
    final digest = hmac.convert(utf8.encode(buffer.toString()));
    return _hex(digest.bytes);
  }

  static String _hex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }
}
