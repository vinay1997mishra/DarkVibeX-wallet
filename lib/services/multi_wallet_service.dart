// Multi-wallet — Binance jaisi wallet list: ek app me saare wallets.
//
// Mr. Wrong (2026-12-07): "Wallet ek baar hi banna chahiye na fir usme
// show saare wallet hone chahiye" + "Jaise binance me saare wallet
// dikhte hain" + "Haa fir ek wallet per tap kar ke uska full wallet
// open ho send receive option ke sath".
// Matlab: app ek baar setup hota hai, uske andar user ke jitne wallets
// hain (alag-alag seed phrase wale) sab dikhte hain — ek hi list me har
// wallet ka naam + balance. List me ek wallet par tap karo to uska full
// wallet khulta hai (balance, coins, transactions) + Send + Receive.
//
// SECURITY (WalletService wale rules yahan bhi lagu hain):
//   1. Har wallet ki seed phrase + private key sirf FlutterSecureStorage
//      me rehti hai (Android Keystore / iOS Keychain) — per-wallet keys
//      `wallet_<id>_mnemonic` etc. SharedPreferences me sirf metadata
//      (id, naam, addresses, date) — kabhi seed/key nahi.
//   2. Seed/key kabhi server par nahi jati, kabhi file me nahi likhi
//      jati, kabhi log me nahi aati.
//   3. ACTIVE wallet ki keys hamesha purani legacy keys
//      (`usdt_wallet_mnemonic` etc.) me bhi mirror hoti hain — taaki
//      WalletService / TronGridService / EvmService / Send screens ko
//      bilkul change na karna pade (wo legacy keys se sign karte hain).
//      Switch karte hi mirror badal jata hai; add/delete bhi mirror
//      update karta hai.
//
// SEED BACKUP: backup sirf PEHLE wallet ki hoti hai (single record).
// Isliye add mode (dusra/teesta wallet) me seed backup SKIP hoti hai —
// warna pehle wallet ka backup overwrite ho jata.

import 'dart:convert';

import 'package:bip39/bip39.dart' as bip39;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wallet_service.dart';

/// Ek wallet ki pehchan — metadata ONLY (seed/key kabhi nahi).
class WalletEntry {
  final String id; // 'wallet-1' ya 'wallet-<epoch-ms>'
  final String name; // 'Wallet 1', 'Wallet 2', ya user ka naam
  final String tronAddress; // T...
  final String evmAddress; // 0x... (Ethereum + BNB dono ka ek hi)
  final String createdAt; // ISO 8601

  const WalletEntry({
    required this.id,
    required this.name,
    required this.tronAddress,
    required this.evmAddress,
    required this.createdAt,
  });

  factory WalletEntry.fromJson(Map<String, dynamic> json) {
    return WalletEntry(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      tronAddress: json['tronAddress']?.toString() ?? '',
      evmAddress: json['evmAddress']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tronAddress': tronAddress,
        'evmAddress': evmAddress,
        'createdAt': createdAt,
      };

  WalletEntry copyWith({String? name}) => WalletEntry(
        id: id,
        name: name ?? this.name,
        tronAddress: tronAddress,
        evmAddress: evmAddress,
        createdAt: createdAt,
      );
}

class MultiWalletService {
  /// Wallet list (metadata JSON) + active wallet id — SharedPreferences.
  static const _kWallets = 'multi_wallets_v1';
  static const _kActiveWalletId = 'active_wallet_id';

  static const _storage = FlutterSecureStorage();

  /// Per-wallet secure-storage keys (seed/key sirf yahan rehte hain).
  static String mnemonicKeyFor(String id) => 'wallet_${id}_mnemonic';
  static String privateKeyKeyFor(String id) => 'wallet_${id}_private_key';
  static String addressKeyFor(String id) => 'wallet_${id}_address';
  static String createdAtKeyFor(String id) => 'wallet_${id}_created_at';

  // ---------------------------------------------------------------------------
  // Pure helpers — bina storage ke test hote hain
  // ---------------------------------------------------------------------------

  /// Metadata JSON parse karo — toota JSON ya aadhi entry ho to skip karo.
  static List<WalletEntry> parseWalletList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final out = <WalletEntry>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final entry = WalletEntry.fromJson(item);
        if (entry.id.isEmpty ||
            entry.tronAddress.isEmpty ||
            entry.evmAddress.isEmpty) {
          continue;
        }
        out.add(entry);
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Naye wallet ka default naam: 'Wallet 1', 'Wallet 2', ...
  static String defaultName(int existingCount) =>
      'Wallet ${existingCount + 1}';

  /// Seed phrase se entry banao (bina save kiye) — galat phrase ho to
  /// throw karta hai. Pure function, test me check hota hai.
  static WalletEntry previewEntry({
    required String id,
    required String mnemonic,
    required String name,
    required String createdAt,
  }) {
    final clean = mnemonic.trim().split(RegExp(r'\s+')).join(' ');
    if (!bip39.validateMnemonic(clean)) {
      throw Exception('This seed phrase is wrong. Check the 12 words again.');
    }
    final derived = WalletService.deriveFromMnemonic(clean);
    final evm = WalletService.deriveEthereumFromMnemonic(clean);
    return WalletEntry(
      id: id,
      name: name,
      tronAddress: derived.address,
      evmAddress: evm.address,
      createdAt: createdAt,
    );
  }

  // ---------------------------------------------------------------------------
  // Migration / reconcile — app start par ek baar (WalletGate se)
  // ---------------------------------------------------------------------------

  /// Purana single wallet (legacy keys) ko list me lao — aur list ko
  /// legacy se reconcile karo. Idempotent hai: har app start par chal
  /// sakta hai, kuch bigadta nahi.
  ///   - Legacy seed hai aur list me uska entry nahi → entry banao.
  ///   - Legacy seed nahi hai aur list me bina-keys wali entries hain
  ///     (purane single-delete se bachi hui) → unhe list se hatao.
  ///   - Active id khaali ho aur wallets hon → pehle wale ko active karo.
  Future<void> ensureMigrated() async {
    final prefs = await SharedPreferences.getInstance();
    var wallets = parseWalletList(prefs.getString(_kWallets));
    final legacyMnemonic =
        await _storage.read(key: WalletService.mnemonicKey);

    if (legacyMnemonic == null || legacyMnemonic.trim().isEmpty) {
      if (wallets.isEmpty) return;
      // Legacy khaali hai — bina-keys wali stale entries hatao.
      final kept = <WalletEntry>[];
      for (final w in wallets) {
        final m = await _storage.read(key: mnemonicKeyFor(w.id));
        if (m != null && m.isNotEmpty) kept.add(w);
      }
      if (kept.length != wallets.length) {
        wallets = kept;
        await _saveList(prefs, wallets);
        await _fixActiveAfterListChange(prefs, wallets);
      }
      return;
    }

    final clean = legacyMnemonic.trim().split(RegExp(r'\s+')).join(' ');
    String tronAddress;
    String evmAddress;
    String privateKeyHex;
    try {
      if (!bip39.validateMnemonic(clean)) return;
      final derived = WalletService.deriveFromMnemonic(clean);
      tronAddress = derived.address;
      privateKeyHex = derived.privateKeyHex;
      evmAddress = WalletService.deriveEthereumFromMnemonic(clean).address;
    } catch (_) {
      // Legacy seed samajh nahi aayi — app ko single-wallet hi rehne do.
      return;
    }

    final exists = wallets.any((w) => w.tronAddress == tronAddress);
    if (!exists) {
      final legacyCreatedAt =
          await _storage.read(key: WalletService.createdAtKey);
      final entry = WalletEntry(
        id: wallets.isEmpty
            ? 'wallet-1'
            : 'wallet-${DateTime.now().millisecondsSinceEpoch}',
        name: defaultName(wallets.length),
        tronAddress: tronAddress,
        evmAddress: evmAddress,
        createdAt: legacyCreatedAt ?? DateTime.now().toIso8601String(),
      );
      await _storage.write(
          key: mnemonicKeyFor(entry.id), value: clean);
      await _storage.write(
          key: privateKeyKeyFor(entry.id), value: privateKeyHex);
      await _storage.write(
          key: addressKeyFor(entry.id), value: tronAddress);
      await _storage.write(
          key: createdAtKeyFor(entry.id), value: entry.createdAt);
      wallets = [...wallets, entry];
      await _saveList(prefs, wallets);
    }

    final activeId = prefs.getString(_kActiveWalletId);
    if (activeId == null || !wallets.any((w) => w.id == activeId)) {
      // Active wahi wallet hai jiski keys legacy me mirror hain.
      final active =
          wallets.firstWhere((w) => w.tronAddress == tronAddress);
      await prefs.setString(_kActiveWalletId, active.id);
    }
  }

  Future<void> _fixActiveAfterListChange(
    SharedPreferences prefs,
    List<WalletEntry> wallets,
  ) async {
    final activeId = prefs.getString(_kActiveWalletId);
    if (wallets.isEmpty) {
      await prefs.remove(_kActiveWalletId);
      return;
    }
    if (activeId == null || !wallets.any((w) => w.id == activeId)) {
      await switchWallet(wallets.first.id);
    }
  }

  Future<void> _saveList(
    SharedPreferences prefs,
    List<WalletEntry> wallets,
  ) async {
    await prefs.setString(
      _kWallets,
      jsonEncode(wallets.map((w) => w.toJson()).toList()),
    );
  }

  // ---------------------------------------------------------------------------
  // List / active
  // ---------------------------------------------------------------------------

  Future<List<WalletEntry>> listWallets() async {
    final prefs = await SharedPreferences.getInstance();
    return parseWalletList(prefs.getString(_kWallets));
  }

  Future<String?> activeWalletId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kActiveWalletId);
  }

  Future<WalletEntry?> activeWallet() async {
    final wallets = await listWallets();
    if (wallets.isEmpty) return null;
    final activeId = await activeWalletId();
    if (activeId != null) {
      for (final w in wallets) {
        if (w.id == activeId) return w;
      }
    }
    return wallets.first;
  }

  // ---------------------------------------------------------------------------
  // Add / switch / rename / delete
  // ---------------------------------------------------------------------------

  /// Seed phrase se ek AUR wallet add karo — active bhi yahi ho jata
  /// hai (legacy keys me mirror). Galat phrase ya duplicate address ho
  /// to throw karta hai.
  Future<WalletEntry> addWallet({
    required String mnemonic,
    String? name,
  }) async {
    final wallets = await listWallets();
    final id = 'wallet-${DateTime.now().millisecondsSinceEpoch}';
    final entry = previewEntry(
      id: id,
      mnemonic: mnemonic,
      name: (name ?? '').trim().isEmpty
          ? defaultName(wallets.length)
          : name!.trim(),
      createdAt: DateTime.now().toIso8601String(),
    );
    if (wallets.any((w) => w.tronAddress == entry.tronAddress)) {
      throw Exception('This wallet is already added.');
    }
    final clean = mnemonic.trim().split(RegExp(r'\s+')).join(' ');
    final privateKeyHex =
        WalletService.deriveFromMnemonic(clean).privateKeyHex;
    // Pehle keys, phir metadata — metadata ho to keys pakki hain.
    await _storage.write(key: mnemonicKeyFor(id), value: clean);
    await _storage.write(key: privateKeyKeyFor(id), value: privateKeyHex);
    await _storage.write(key: addressKeyFor(id), value: entry.tronAddress);
    await _storage.write(key: createdAtKeyFor(id), value: entry.createdAt);
    final prefs = await SharedPreferences.getInstance();
    await _saveList(prefs, [...wallets, entry]);
    await switchWallet(id);
    return entry;
  }

  /// Us wallet ki seed phrase (12 words) — delete page par dikhane ke
  /// liye. Sirf is phone par stored seed milti hai, server se nahi.
  Future<String?> getMnemonic(String id) async {
    return _storage.read(key: mnemonicKeyFor(id));
  }

  /// Wallet switch karo — uski keys legacy keys me mirror hoti hain,
  /// taaki WalletService / Send screens bina change ke usi wallet se
  /// sign karein. Active id bhi set hoti hai.
  Future<void> switchWallet(String id) async {
    final mnemonic = await _storage.read(key: mnemonicKeyFor(id));
    final privateKey = await _storage.read(key: privateKeyKeyFor(id));
    final address = await _storage.read(key: addressKeyFor(id));
    final createdAt = await _storage.read(key: createdAtKeyFor(id));
    if (mnemonic == null ||
        mnemonic.isEmpty ||
        privateKey == null ||
        privateKey.isEmpty ||
        address == null ||
        address.isEmpty) {
      throw Exception('Wallet not found on this phone.');
    }
    await _storage.write(key: WalletService.mnemonicKey, value: mnemonic);
    await _storage.write(key: WalletService.privateKeyKey, value: privateKey);
    await _storage.write(key: WalletService.addressKey, value: address);
    if (createdAt != null && createdAt.isNotEmpty) {
      await _storage.write(
          key: WalletService.createdAtKey, value: createdAt);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveWalletId, id);
  }

  Future<void> renameWallet(String id, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final wallets = parseWalletList(prefs.getString(_kWallets));
    final updated =
        wallets.map((w) => w.id == id ? w.copyWith(name: clean) : w).toList();
    await _saveList(prefs, updated);
  }

  /// Wallet delete karo — uski keys + metadata mit jati hai.
  /// Active wallet delete hua to pehle bacha hua wallet active hota
  /// hai; koi wallet na bache to legacy keys bhi mit jati hain aur
  /// true return hota hai (koi wallet nahi bacha — Welcome screen).
  Future<bool> deleteWallet(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final wallets = parseWalletList(prefs.getString(_kWallets));
    final wasActive = prefs.getString(_kActiveWalletId) == id;
    await _storage.delete(key: mnemonicKeyFor(id));
    await _storage.delete(key: privateKeyKeyFor(id));
    await _storage.delete(key: addressKeyFor(id));
    await _storage.delete(key: createdAtKeyFor(id));
    final remaining = wallets.where((w) => w.id != id).toList();
    await _saveList(prefs, remaining);
    if (!wasActive) return false;
    if (remaining.isEmpty) {
      await _storage.delete(key: WalletService.mnemonicKey);
      await _storage.delete(key: WalletService.privateKeyKey);
      await _storage.delete(key: WalletService.addressKey);
      await _storage.delete(key: WalletService.createdAtKey);
      await prefs.remove(_kActiveWalletId);
      return true;
    }
    await switchWallet(remaining.first.id);
    return false;
  }

  /// Saare wallets ek saath delete karo (auto signout — 2 months
  /// inactivity). Per-wallet secrets + metadata + active id sab saaf.
  /// Legacy mirror keys WalletService.deleteWallet() se hat-ti hain
  /// (caller karta hai). Recovery wallet aur owner lock ko nahi chhedta.
  Future<void> deleteAllWallets() async {
    final prefs = await SharedPreferences.getInstance();
    final wallets = parseWalletList(prefs.getString(_kWallets));
    for (final w in wallets) {
      await _storage.delete(key: mnemonicKeyFor(w.id));
      await _storage.delete(key: privateKeyKeyFor(w.id));
      await _storage.delete(key: addressKeyFor(w.id));
      await _storage.delete(key: createdAtKeyFor(w.id));
    }
    await prefs.remove(_kWallets);
    await prefs.remove(_kActiveWalletId);
  }
}
