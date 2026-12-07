// TOTP two-factor authentication (Google Authenticator jaisi app).
//
// Phone par LOCAL hai — koi server nahi, koi SMS/email nahi.
//   - Secret (base32) sirf FlutterSecureStorage me rehta hai — seed ki
//     tarah, server par kabhi nahi jata.
//   - Owner lock (PIN + biometric) ke saath OPTIONAL second factor hai:
//     owner login aur har app open par 6-digit code maanga jata hai
//     (Cloudflare/Oracle jaisa — har baar, ek baar nahi).
//   - Code = RFC 6238 TOTP: HMAC-SHA1, 30-second step, 6 digit.
//     Verify karte waqt ±1 step ka window allowed hai (phone ki ghadi
//     thodi aage-peeche ho to bhi code chale).
//   - Authenticator kho jaye to AppLockScreen par seed phrase se 2FA
//     band kiya ja sakta hai (seed active wallet se match honi chahiye).
//
// Koi naya package nahi — HMAC-SHA1 pointycastle se (pehle se dependency
// hai), base32 haath se likha hai, QR ke liye qr_flutter pehle se hai.

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/digests/sha1.dart';
import 'package:pointycastle/macs/hmac.dart';

class TwoFactorService {
  /// TOTP secret (base32) — secure storage me.
  static const String secretKey = 'two_factor_secret';

  /// 'true' jab 2FA on ho — secret hone se pehle confirm hota hai.
  static const String enabledKey = 'two_factor_enabled';

  static const _storage = FlutterSecureStorage();

  final FlutterSecureStorage _store;

  TwoFactorService({FlutterSecureStorage? storage})
      : _store = storage ?? _storage;

  // ---------------------------------------------------------------------------
  // Pure helpers — bina storage ke test hote hain
  // ---------------------------------------------------------------------------

  static const _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Naya random TOTP secret (160-bit, base32, 32 chars).
  static String generateSecret([int bytes = 20]) {
    final random = Random.secure();
    final data = Uint8List.fromList(
      List.generate(bytes, (_) => random.nextInt(256)),
    );
    return base32Encode(data);
  }

  /// RFC 4648 base32 (bina padding) — authenticator apps yehi samajhte hain.
  static String base32Encode(List<int> bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        bitsLeft -= 5;
        out.write(_base32Alphabet[(buffer >> bitsLeft) & 31]);
      }
    }
    if (bitsLeft > 0) {
      out.write(_base32Alphabet[(buffer << (5 - bitsLeft)) & 31]);
    }
    return out.toString();
  }

  /// Base32 decode — padding ('=') aur space ho to bhi chalta hai.
  /// Galat character ho to FormatException.
  static Uint8List base32Decode(String input) {
    final clean =
        input.trim().replaceAll('=', '').replaceAll(' ', '').toUpperCase();
    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < clean.length; i++) {
      final value = _base32Alphabet.indexOf(clean[i]);
      if (value < 0) {
        throw FormatException('Invalid base32 character: ${clean[i]}');
      }
      buffer = (buffer << 5) | value;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bitsLeft -= 8;
        out.add((buffer >> bitsLeft) & 0xff);
      }
    }
    return Uint8List.fromList(out);
  }

  /// RFC 6238 TOTP code (6 digit) — [secret] base32, [time] se counter.
  static String codeForSecret(String secret, DateTime time) {
    final secretBytes = base32Decode(secret);
    final counter = time.millisecondsSinceEpoch ~/ 1000 ~/ 30;
    final msg = Uint8List(8);
    var c = counter;
    for (var i = 7; i >= 0; i--) {
      msg[i] = c & 0xff;
      c >>= 8;
    }
    final hmac = HMac(SHA1Digest(), 64);
    hmac.init(KeyParameter(secretBytes));
    final hash = Uint8List(20);
    hmac.update(msg, 0, msg.length);
    hmac.doFinal(hash, 0);
    final offset = hash[19] & 0x0f;
    final binary = ((hash[offset] & 0x7f) << 24) |
        ((hash[offset + 1] & 0xff) << 16) |
        ((hash[offset + 2] & 0xff) << 8) |
        (hash[offset + 3] & 0xff);
    return (binary % 1000000).toString().padLeft(6, '0');
  }

  /// [code] sahi hai ya nahi — [window] step aage-peeche bhi chalta hai.
  static bool verifyCodeForSecret(
    String secret,
    String code,
    DateTime time, {
    int window = 1,
  }) {
    final clean = code.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(clean)) return false;
    for (var i = -window; i <= window; i++) {
      if (codeForSecret(secret, time.add(Duration(seconds: 30 * i))) ==
          clean) {
        return true;
      }
    }
    return false;
  }

  /// Authenticator app me scan/add karne ke liye otpauth URL.
  static String otpauthUrl(
    String secret, {
    String account = 'VybeD Wallet',
    String issuer = 'VybeD Wallet',
  }) {
    final issuerEnc = Uri.encodeComponent(issuer);
    final accountEnc = Uri.encodeComponent(account);
    return 'otpauth://totp/$issuerEnc:$accountEnc'
        '?secret=$secret&issuer=$issuerEnc';
  }

  // ---------------------------------------------------------------------------
  // Storage — secret + on/off (secure storage, phone par hi)
  // ---------------------------------------------------------------------------

  /// True sirf tab jab 2FA on ho AUR secret save ho.
  Future<bool> isEnabled() async {
    final enabled = await _store.read(key: enabledKey);
    if (enabled != 'true') return false;
    final secret = await _store.read(key: secretKey);
    return secret != null && secret.isNotEmpty;
  }

  /// Naya secret banao aur save karo — abhi ON nahi hota. ON tab hota
  /// hai jab pehla code verify ho jaye ([confirmEnabled]).
  Future<String> setupNewSecret() async {
    final secret = generateSecret();
    await _store.write(key: secretKey, value: secret);
    return secret;
  }

  /// Pehla code verify hone ke baad 2FA ON karo.
  Future<void> confirmEnabled() async {
    await _store.write(key: enabledKey, value: 'true');
  }

  /// 2FA band karo — secret bhi delete ho jata hai.
  Future<void> disable() async {
    await _store.delete(key: secretKey);
    await _store.delete(key: enabledKey);
  }

  /// [code] verify karo — 2FA on ho aur code sahi ho to true.
  /// Secret na ho ya code galat ho to false, kabhi throw nahi.
  Future<bool> verify(String code, {DateTime? now}) async {
    try {
      final secret = await _store.read(key: secretKey);
      if (secret == null || secret.isEmpty) return false;
      return verifyCodeForSecret(secret, code, now ?? DateTime.now());
    } catch (_) {
      return false;
    }
  }
}
