import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_erase_code.dart';
import 'package:thirty/core/analytics/usage_identity.dart';
import 'package:thirty/core/analytics/usage_sha256.dart';

String hex(List<int> b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

/// SHA-256 and the erasure-only fallback code (I-2 mandate §10).
void main() {
  test('SHA-256: FIPS 180-4 example vectors', () {
    expect(
      hex(usageSha256(utf8.encode(''))),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      hex(usageSha256(utf8.encode('abc'))),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      hex(
        usageSha256(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
      ),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
    expect(
      hex(usageSha256(List.filled(1000000, 0x61))),
      'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    );
    // Lengths around the 55/56/64-byte padding boundaries stay consistent.
    for (final n in [55, 56, 63, 64, 65, 119, 120]) {
      expect(usageSha256(List.filled(n, 7)), hasLength(32));
    }
  });

  group('erase code: base64url(SHA-256("thirty-usage-erase-v1" ‖ secret))', () {
    // Reference values computed independently with Python's hashlib over the
    // 32 raw key bytes.
    const vectors = {
      'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8':
          'JieNFT8VQJVtQNgoXrrLsm0-zGUoAruvIuaSrkgPcko',
      '__________________________________________8':
          'y95DZ_dgGIZYlI2zgCYwWMjs2WFk5ieM2RgO88W6dd4',
    };

    test('known vectors', () {
      for (final MapEntry(key: secret, value: code) in vectors.entries) {
        expect(usageEraseCode(secret), code);
      }
    });

    test('43 characters, unpadded base64url, decoding to 32 bytes', () {
      for (final code in vectors.values) {
        expect(code, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
        expect(base64Url.decode('$code='), hasLength(32));
      }
    });

    test('domain-separated: not the plain hash of the key, and never the key '
        'itself', () {
      const secret = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
      final plain = usageBase64UrlNoPad(usageSha256(usageSecretBytes(secret)!));
      expect(plain, 'Yw3NKWbEM2aRElRIu7JbT_QSpJxzLbLIq8G4WBvXEN0');
      expect(usageEraseCode(secret), isNot(plain));
      expect(usageEraseCode(secret), isNot(secret));
    });

    test('anything but a valid key gives no code', () {
      for (final bad in [
        '',
        'short',
        'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=',
        'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh9', // non-canonical tail
        'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdH+8',
      ]) {
        expect(usageEraseCode(bad), isNull, reason: bad);
      }
    });
  });

  test('identity formats: UUID v4 and 32-byte keys from a secure source', () {
    final ids = SecureUsageIdentitySource();
    final seen = <String>{};
    for (var i = 0; i < 200; i++) {
      final id = ids.newInstallId();
      expect(isUsageUuidV4(id), isTrue, reason: id);
      expect(seen.add(id), isTrue);
      final secret = ids.newInstallSecret();
      expect(usageSecretBytes(secret), hasLength(32));
      expect(isUsageUuidV4(ids.newEventId()), isTrue);
    }
  });
}
