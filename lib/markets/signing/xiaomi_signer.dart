import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// 小米应用商店 SIG 生成。
///
/// 流程:对每个参数(文件则取整文件 MD5)计算 MD5,组成
/// `{"password": 访问密码(私钥), "sig":[{"name":..,"hash":..}]}`,
/// 再用开放平台分配的公钥做 RSA(PKCS#1 v1.5)加密,输出小写十六进制。
/// 明文超过单块上限时按密钥长度分段加密后拼接(官方示例同此方式)。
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
    final data = Uint8List.fromList(utf8.encode(payload));
    // PKCS#1 v1.5 单块可加密长度 = 密钥字节数 - 11(1024位=117, 2048位=245)。
    final keyBytes = (publicKey.modulus!.bitLength + 7) ~/ 8;
    final maxChunk = keyBytes - 11;
    if (maxChunk <= 0) throw const FormatException('小米公钥长度异常');
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < data.length; i += maxChunk) {
      final end = min(i + maxChunk, data.length);
      final cipher = PKCS1Encoding(RSAEngine())
        ..init(true, PublicKeyParameter<RSAPublicKey>(publicKey));
      out.add(cipher.process(Uint8List.sublistView(data, i, end)));
    }
    return _hex(out.toBytes());
  }

  static String md5Hex(List<int> bytes) => md5.convert(bytes).toString();

  static String md5OfString(String value) =>
      md5.convert(utf8.encode(value)).toString();

  /// 规范化平台公钥,兼容:
  /// 1. PEM 证书(-----BEGIN CERTIFICATE-----)或公钥(SPKI / PKCS#1);
  /// 2. 复制粘贴导致头尾残缺(如 END 标记缺空格、与 base64 同行粘连);
  /// 3. 裸 base64 文本。
  /// 证书会提取其中的公钥;统一输出标准 PEM,无法识别时抛 [FormatException]。
  static String normalizePublicKeyPem(String raw) {
    final text = raw.replaceAll('\uFEFF', '').trim();
    if (text.isEmpty) throw const FormatException('公钥内容为空');
    // 去掉全部 PEM 标记(含缺空格/同行粘连/尾部缺失片段),再剔除非 base64 字符。
    final b64 = text
        .replaceAll(RegExp(r'-{2,}[^-]*-{2,}'), '')
        .replaceAll(RegExp(r'-{2,}[^\n]*$', multiLine: true), '')
        .replaceAll(RegExp(r'-{2,}'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
    if (b64.isEmpty) throw const FormatException('未找到公钥 Base64 内容');
    return _pemFromAnyDer(_decodeBase64Loose(b64));
  }

  /// 规范化本地公钥文件内容(支持文本 PEM 或二进制 DER 证书/公钥)。
  static String normalizePublicKeyFile(List<int> bytes) {
    try {
      return _pemFromAnyDer(Uint8List.fromList(bytes));
    } catch (_) {
      // 不是二进制 DER,按文本解析。
    }
    return normalizePublicKeyPem(utf8.decode(bytes, allowMalformed: true));
  }

  static Uint8List _decodeBase64Loose(String b64) {
    try {
      return base64.decode(b64);
    } on FormatException {
      final pad = (4 - b64.length % 4) % 4;
      if (pad == 0) {
        throw const FormatException('公钥 Base64 内容无法解码');
      }
      try {
        return base64.decode(b64 + '=' * pad);
      } on FormatException {
        throw const FormatException('公钥 Base64 内容无法解码');
      }
    }
  }

  /// 识别 DER 类型(证书/SPKI/PKCS#1),统一转为公钥 PEM。
  static String _pemFromAnyDer(Uint8List der) {
    final ASN1Sequence top;
    try {
      top = ASN1Sequence.fromBytes(der);
    } catch (_) {
      throw const FormatException('公钥内容不是有效的 PEM/DER 格式');
    }
    final els = top.elements;
    // PKCS#1 RSAPublicKey: SEQUENCE { modulus, exponent }
    if (els.length == 2 && els[0] is ASN1Integer && els[1] is ASN1Integer) {
      return _pem('RSA PUBLIC KEY', der);
    }
    // SPKI: SEQUENCE { AlgorithmIdentifier, subjectPublicKey }
    if (els.length == 2 && els[0] is ASN1Sequence && els[1] is ASN1BitString) {
      return _pem('PUBLIC KEY', der);
    }
    // X.509 证书: SEQUENCE { tbsCertificate, signatureAlgorithm, signatureValue }
    if (els.length >= 3 && els[0] is ASN1Sequence) {
      final tbs = els[0] as ASN1Sequence;
      for (final e in tbs.elements) {
        if (e is ASN1Sequence &&
            e.elements.length == 2 &&
            e.elements[0] is ASN1Sequence &&
            e.elements[1] is ASN1BitString) {
          final spki = ASN1Sequence()
            ..add(e.elements[0])
            ..add(e.elements[1]);
          return _pem('PUBLIC KEY', spki.encodedBytes);
        }
      }
    }
    throw const FormatException('无法识别的公钥/证书格式');
  }

  static String _pem(String label, List<int> der) {
    final b64 = base64.encode(der);
    final sb = StringBuffer('-----BEGIN $label-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      sb.writeln(b64.substring(i, min(i + 64, b64.length)));
    }
    sb.write('-----END $label-----');
    return sb.toString();
  }

  /// 解析 PEM 公钥(PKCS#1 RSAPublicKey 或 X.509 SubjectPublicKeyInfo)。
  RSAPublicKey parsePublicKey(String pem) {
    final normalized = normalizePublicKeyPem(pem);
    final body = normalized
        .replaceAll(RegExp(r'-----[^-]*-----'), '')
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
