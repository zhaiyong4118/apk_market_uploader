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

    test('1024 位公钥超长明文按单块上限分段加密并可逐段解密', () {
      final pub1024 = File('test/fixtures/pub1024.pem').readAsStringSync();
      final priv1024 = File('test/fixtures/priv1024.pem').readAsStringSync();
      final paramMd5 = {
        'RequestData': XiaomiSigner.md5OfString('{"userName":"a@b.c"}'),
        'apk': '0123456789abcdef0123456789abcdef',
      };
      final sig = signer.buildSig(
        paramMd5: paramMd5,
        accessPassword: 'my-access-password',
        publicKeyPem: pub1024,
      );
      final encrypted = _fromHex(sig);
      expect(encrypted.length, 256,
          reason: '1024位公钥单块128字节，明文超长应分2段');
      final priv = _parsePrivate(priv1024);
      final plain = <int>[];
      for (var i = 0; i < encrypted.length; i += 128) {
        final cipher = PKCS1Encoding(RSAEngine())
          ..init(false, PrivateKeyParameter<RSAPrivateKey>(priv));
        plain.addAll(cipher.process(encrypted.sublist(i, i + 128)));
      }
      final payload = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      expect(payload['password'], 'my-access-password');
      expect((payload['sig'] as List).length, 2);
    });

    test('2048 位公钥下超长访问密码同样分段加密', () {
      final password = 'p' * 300;
      final sig = signer.buildSig(
        paramMd5: {'RequestData': 'a' * 32},
        accessPassword: password,
        publicKeyPem: pubPem,
      );
      final encrypted = _fromHex(sig);
      expect(encrypted.length, 512,
          reason: '2048位公钥单块256字节，超长明文应分2段');
      final priv = _parsePrivate(privPem);
      final plain = <int>[];
      for (var i = 0; i < encrypted.length; i += 256) {
        final cipher = PKCS1Encoding(RSAEngine())
          ..init(false, PrivateKeyParameter<RSAPrivateKey>(priv));
        plain.addAll(cipher.process(encrypted.sublist(i, i + 256)));
      }
      final payload = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      expect(payload['password'], password);
    });
  });

  group('XiaomiSigner 公钥规范化', () {
    const signer = XiaomiSigner();
    final certPem = File('test/fixtures/cert.pem').readAsStringSync();
    final certDer = File('test/fixtures/cert.der').readAsBytesSync();
    final pkcs1Pem = File('test/fixtures/pub_pkcs1.pem').readAsStringSync();

    test('证书 PEM 自动提取公钥并可解析', () {
      final pem = XiaomiSigner.normalizePublicKeyPem(certPem);
      expect(pem, startsWith('-----BEGIN PUBLIC KEY-----'));
      expect(pem, isNot(contains('CERTIFICATE')));
      final key = signer.parsePublicKey(pem);
      expect(key.modulus!.bitLength, greaterThanOrEqualTo(2048));
      expect(key.exponent, BigInt.from(65537));
    });

    test('容忍粘贴导致 PEM 头尾残缺(END 缺空格且与 base64 同行粘连)', () {
      final body = certPem
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('-----'))
          .join();
      final dirty = '$body-----ENDCERTIFICATE-----';
      final pem = XiaomiSigner.normalizePublicKeyPem(dirty);
      final key = signer.parsePublicKey(pem);
      expect(key.exponent, BigInt.from(65537));
    });

    test('二进制 DER 证书文件可直接解析', () {
      final pem = XiaomiSigner.normalizePublicKeyFile(certDer);
      expect(pem, startsWith('-----BEGIN PUBLIC KEY-----'));
      final fromDer = signer.parsePublicKey(pem);
      final fromPem = signer.parsePublicKey(certPem);
      expect(fromDer.modulus, fromPem.modulus);
    });

    test('裸 base64 与 PKCS#1 公钥均支持', () {
      final raw =
          pubPem.split('\n').where((l) => !l.startsWith('-----')).join();
      expect(signer.parsePublicKey(raw).exponent, BigInt.from(65537));
      final p1 = signer.parsePublicKey(pkcs1Pem);
      final p2 = signer.parsePublicKey(pubPem);
      expect(p1.modulus, p2.modulus);
    });

    test('非法内容抛 FormatException', () {
      expect(
        () => XiaomiSigner.normalizePublicKeyPem(''),
        throwsFormatException,
      );
      expect(
        () => XiaomiSigner.normalizePublicKeyPem('not a key'),
        throwsFormatException,
      );
      expect(
        () => XiaomiSigner.normalizePublicKeyFile(utf8.encode('hello')),
        throwsFormatException,
      );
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
