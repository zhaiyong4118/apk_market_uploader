import 'dart:convert';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// 小米应用商店 SIG 生成。
///
/// 流程:对每个参数(文件则取整文件 MD5)计算 MD5,组成
/// `{"password": 访问密码(私钥), "sig":[{"name":..,"hash":..}]}`,
/// 再用开放平台分配的公钥做 RSA(PKCS#1 v1.5)加密,输出小写十六进制。
class XiaomiSigner {
  const XiaomiSigner();

  /// [paramMd5]:参数名 -> 该参数值的 MD5(文件用文件内容 MD5,普通值用其字符串 MD5)。
  /// [accessPassword]:平台分配的私钥 / 访问密码。
  /// [publicKeyPem]:平台分配的公钥(PEM,支持 PKCS#1 与 SPKI)。
  String buildSig({
    required Map<String, String> paramMd5,
    required String accessPassword,
    required String publicKeyPem,
  }) {
    final payload = jsonEncode({
      'password': accessPassword,
      'sig': [
        for (final e in paramMd5.entries) {'name': e.key, 'hash': e.value},
      ],
    });
    final publicKey = parsePublicKey(publicKeyPem);
    final cipher = PKCS1Encoding(RSAEngine())
      ..init(
        true,
        PublicKeyParameter<RSAPublicKey>(publicKey),
      );
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(payload)));
    return _hex(encrypted);
  }

  static String md5Hex(List<int> bytes) => md5.convert(bytes).toString();

  static String md5OfString(String value) =>
      md5.convert(utf8.encode(value)).toString();

  /// 解析 PEM 公钥(PKCS#1 RSAPublicKey 或 X.509 SubjectPublicKeyInfo)。
  RSAPublicKey parsePublicKey(String pem) {
    final body = pem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll('-----BEGIN RSA PUBLIC KEY-----', '')
        .replaceAll('-----END RSA PUBLIC KEY-----', '')
        .replaceAll(RegExp(r'\s+'), '');
    final der = base64.decode(body);
    final top = ASN1Sequence.fromBytes(der);

    ASN1Sequence rsaSeq;
    if (top.elements.first is ASN1Integer) {
      // PKCS#1: SEQUENCE { modulus, exponent }
      rsaSeq = top;
    } else {
      // SPKI: SEQUENCE { AlgorithmIdentifier, BIT STRING { RSAPublicKey } }
      final bitString = top.elements[1] as ASN1BitString;
      rsaSeq = ASN1Sequence.fromBytes(bitString.contentBytes());
    }
    final modulus = (rsaSeq.elements[0] as ASN1Integer).valueAsBigInteger;
    final exponent = (rsaSeq.elements[1] as ASN1Integer).valueAsBigInteger;
    return RSAPublicKey(modulus, exponent);
  }

  static String _hex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }
}
