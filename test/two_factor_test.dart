// TOTP 2FA tests — RFC 6238 vectors (SHA-1) + storage-backed
// enable/verify/disable. Koi network nahi, koi real seed nahi.
// Run with: flutter test

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/services/two_factor_service.dart';

/// RFC 6238 test secret — ASCII "12345678901234567890".
const _rfcSecret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

/// Secure storage mock (in-memory map) — me_page_test jaisa pattern.
final Map<String, String> _secureValues = {};

void _mockSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (MethodCall call) async {
      final args = call.arguments;
      final key = args is Map ? args['key'] as String? : null;
      if (key == null) return null;
      switch (call.method) {
        case 'read':
          return _secureValues[key];
        case 'write':
          final value = args is Map ? args['value'] as String? : null;
          if (value != null) _secureValues[key] = value;
          return null;
        case 'delete':
          _secureValues.remove(key);
          return null;
      }
      return null;
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_mockSecureStorage);
  setUp(_secureValues.clear);

  group('TwoFactorService (pure)', () {
    test('base32 round-trip: ASCII secret', () {
      const ascii = '12345678901234567890';
      expect(
        TwoFactorService.base32Encode(ascii.codeUnits),
        _rfcSecret,
      );
      expect(
        TwoFactorService.base32Decode(_rfcSecret),
        Uint8List.fromList(ascii.codeUnits),
      );
    });

    test('generateSecret: 32 chars, base32 only, har baar alag', () {
      final a = TwoFactorService.generateSecret();
      final b = TwoFactorService.generateSecret();
      expect(a.length, 32);
      expect(RegExp(r'^[A-Z2-7]{32}$').hasMatch(a), isTrue);
      expect(a, isNot(b));
    });

    test('RFC 6238 vectors (SHA-1, 6-digit)', () {
      // RFC 6238 Appendix B ke 8-digit vectors ke aakhri 6 digit
      // (10^6, 10^8 ko divide karta hai, isliye barabar hain):
      // 59 -> 94287082, 1111111109 -> 07081804,
      // 1111111111 -> 14050471, 1234567890 -> 89005924,
      // 2000000000 -> 69279037, 20000000000 -> 65353130.
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
        ),
        '287082',
      );
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(1111111109 * 1000, isUtc: true),
        ),
        '081804',
      );
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(1111111111 * 1000, isUtc: true),
        ),
        '050471',
      );
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(1234567890 * 1000, isUtc: true),
        ),
        '005924',
      );
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(2000000000 * 1000, isUtc: true),
        ),
        '279037',
      );
      expect(
        TwoFactorService.codeForSecret(
          _rfcSecret,
          DateTime.fromMillisecondsSinceEpoch(20000000000 * 1000, isUtc: true),
        ),
        '353130',
      );
    });

    test('verify: ±1 step chalta hai, ±3 step nahi', () {
      final now =
          DateTime.fromMillisecondsSinceEpoch(1111111109 * 1000, isUtc: true);
      const code = '081804';
      expect(
        TwoFactorService.verifyCodeForSecret(_rfcSecret, code, now),
        isTrue,
      );
      expect(
        TwoFactorService.verifyCodeForSecret(
          _rfcSecret,
          code,
          now.add(const Duration(seconds: 30)),
        ),
        isTrue,
      );
      expect(
        TwoFactorService.verifyCodeForSecret(
          _rfcSecret,
          code,
          now.subtract(const Duration(seconds: 30)),
        ),
        isTrue,
      );
      expect(
        TwoFactorService.verifyCodeForSecret(
          _rfcSecret,
          code,
          now.add(const Duration(seconds: 90)),
        ),
        isFalse,
      );
      expect(
        TwoFactorService.verifyCodeForSecret(_rfcSecret, '000000', now),
        isFalse,
      );
      expect(
        TwoFactorService.verifyCodeForSecret(_rfcSecret, 'abc', now),
        isFalse,
      );
    });

    test('otpauth URL: totp scheme + secret + issuer', () {
      final url = TwoFactorService.otpauthUrl(_rfcSecret);
      expect(url, startsWith('otpauth://totp/'));
      expect(url, contains('secret=$_rfcSecret'));
      expect(url, contains('issuer=VybeD%20Wallet'));
    });
  });

  group('TwoFactorService (storage)', () {
    test('setup -> confirm -> verify -> disable', () async {
      final service = TwoFactorService();
      expect(await service.isEnabled(), isFalse);

      final secret = await service.setupNewSecret();
      expect(secret.length, 32);
      // Confirm se pehle ON nahi hota.
      expect(await service.isEnabled(), isFalse);

      final now = DateTime.now();
      final code = TwoFactorService.codeForSecret(secret, now);
      await service.confirmEnabled();
      expect(await service.isEnabled(), isTrue);
      expect(await service.verify(code, now: now), isTrue);
      expect(await service.verify('000000', now: now), isFalse);

      await service.disable();
      expect(await service.isEnabled(), isFalse);
      expect(await service.verify(code, now: now), isFalse);
    });
  });
}
