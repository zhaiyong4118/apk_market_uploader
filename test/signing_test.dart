import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';

import 'package:apk_market_uploader/markets/signing/vivo_signer.dart';
import 'package:apk_market_uploader/markets/signing/xiaomi_signer.dart';

/// 从 PKCS#1 私钥 PEM 解析出 RSAPrivateKey(仅测试解密用)。
RSAPrivateKey _parsePrivate(String pem) {
  final body = pem
      .replaceAll('-----BEGIN PRIVATE KEY-----', '')
      .replaceAll('-----END PRIVATE KEY-----', '')
      .replaceAll('-----BEGIN RSA PRIVATE KEY-----', '')
      .replaceAll('-----END RSA PRIVATE KEY-----', '')
      .replaceAll(RegExp(r'\s+'), '');
  final der = base64.decode(body);
  // PKCS#8: SEQUENCE { version, AlgorithmIdentifier, OCTET STRING { RSAPrivateKey } }
  ASN1Sequence rsaSeq;
  final top = ASN1Sequence.fromBytes(der);
  if (top.elements.length >= 3 && top.elements[2] is ASN1OctetString) {
    final inner = (top.elements[2] as ASN1OctetString).contentBytes();
    rsaSeq = ASN1Sequence.fromBytes(inner);
  } else {
    rsaSeq = top;
  }
  final n = (rsaSeq.elements[1] as ASN1Integer).valueAsBigInteger;
  final d = (rsaSeq.elements[3] as ASN1Integer).valueAsBigInteger;
  final p = (rsaSeq.elements[4] as ASN1Integer).valueAsBigInteger;
  final q = (rsaSeq.elements[5] as ASN1Integer).valueAsBigInteger;
  return RSAPrivateKey(n, d, p, q);
}

void main() {
  final pubPem =
      File('test/fixtures/pub.pem').readAsStringSync();
  final privPem =
      File('test/fixtures/priv.pem').readAsStringSync();

  group('XiaomiSigner', () {
    const signer = XiaomiSigner();

    test('解析 SPKI 公钥', () {
      final key = signer.parsePublicKey(pubPem);
      expect(key.modulus!.bitLength, greaterThanOrEqualTo(2048));
      expect(key.exponent, BigInt.from(65537));
    });

    test('buildSig 输出可被私钥解密还原(结构正确)', () {
      final paramMd5 = {
        'RequestData': XiaomiSigner.md5OfString('{"userName":"a@b.c"}'),
        'apk': '0123456789abcdef0123456789abcdef',
      };
      final sig = signer.buildSig(
        paramMd5: paramMd5,
        accessPassword: 'my-access-password',
        publicKeyPem: pubPem,
      );
      // 十六进制小写
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(sig), isTrue);

      final cipher = PKCS1Encoding(RSAEngine())
        ..init(false, PrivateKeyParameter<RSAPrivateKey>(_parsePrivate(privPem)));
      final decrypted = cipher.process(_fromHex(sig));
      final payload = jsonDecode(utf8.decode(decrypted)) as Map<String, dynamic>;
      expect(payload['password'], 'my-access-password');
      final sigList = payload['sig'] as List;
      expect(sigList.length, 2);
      expect(sigList[0]['name'], 'RequestData');
      expect(sigList[1]['hash'], paramMd5['apk']);
    });
  });

  group('VivoSigner', () {
    const signer = VivoSigner();
    test('签名稳定且为 64 位十六进制', () {
      final p1 = {'access_key': 'k', 'method': 'app.update.app', 'timestamp': '1'};
      final p2 = {'timestamp': '1', 'method': 'app.update.app', 'access_key': 'k'};
      final s1 = signer.sign(p1, 'secret');
      final s2 = signer.sign(p2, 'secret');
      expect(s1.length, 64);
      expect(s1, s2, reason: '与参数顺序无关(按 key 排序)');
      expect(signer.sign(p1, 'other'), isNot(s1));
    });
    test('待签名串为 key=value&key=value 拼接', () {
      final s = signer.sign(
        {'access_key': 'k', 'method': 'app.update.app', 'timestamp': '1'},
        'secret',
      );
      expect(s, '62ac230084faed8b027c47daa599fad3a7e6ef367080f92d1086ebbff733e822');
    });
  });
}

Uint8List _fromHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
