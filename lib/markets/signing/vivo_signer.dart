import 'dart:convert';

import 'package:crypto/crypto.dart';

/// vivo 开放平台签名:HMAC-SHA256,十六进制小写。
///
/// 规则:公共参数 + 业务参数按 key 的 ascii 升序排列,拼接
/// `key`+`value`(无分隔符)形成待签名字符串,再以 accessSecret 做
/// HmacSHA256。上传文件接口需剔除 `file` 参数后再签名。
class VivoSigner {
  const VivoSigner();

  String sign(Map<String, dynamic> params, String accessSecret) {
    final keys = params.keys.toList()..sort();
    final buffer = StringBuffer();
    for (final k in keys) {
      final v = params[k];
      if (v == null) continue;
      buffer.write('$k$v');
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
