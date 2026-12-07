// Multi-wallet tests — Binance jaisi wallet list.
//
// Pure tests (parse/defaultName/previewEntry) + storage-backed tests
// (add/switch/rename/delete/migrate) — mock pattern me_page_test jaisa:
// SharedPreferences.setMockInitialValues + flutter_secure_storage channel
// mock (read/write/delete). Koi network nahi, koi real seed nahi —
// test mnemonics public BIP39 test vectors hain.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usdt_wallet_app/services/multi_wallet_service.dart';
import 'package:usdt_wallet_app/services/wallet_service.dart';

/// Public BIP39 test vector — Hardhat account #0.
const _mnemonic1 =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

/// Public BIP39 test vector (dusra wallet).
const _mnemonic2 =
    'legal winner thank year wave sausage worth useful legal winner thank yellow';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Mock secure storage (in-memory map).
  final secure = <String, String>{};
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args =
            (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
        switch (call.method) {
          case 'read':
            return secure[args['key'] as String?];
          case 'write':
            secure[args['key'] as String] = args['value'] as String;
            return null;
          case 'delete':
            secure.remove(args['key'] as String);
            return null;
          case 'deleteAll':
            secure.clear();
            return null;
          case 'readAll':
            return Map<String, String>.from(secure);
          default:
            return null;
        }
      },
    );
  });

  setUp(() {
    secure.clear();
    SharedPreferences.setMockInitialValues({});
  });

  group('MultiWalletService — pure helpers', () {
    test('defaultName: Wallet 1, Wallet 2, ...', () {
      expect(MultiWalletService.defaultName(0), 'Wallet 1');
      expect(MultiWalletService.defaultName(1), 'Wallet 2');
      expect(MultiWalletService.defaultName(4), 'Wallet 5');
    });

    test('parseWalletList: valid JSON round-trip karta hai', () {
      const entry = WalletEntry(
        id: 'wallet-1',
        name: 'Wallet 1',
        tronAddress: 'TKgYEz1234567890abcdefNCYi',
        evmAddress: '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266',
        createdAt: '2026-12-07T00:00:00.000',
      );
      final raw =
          '[{"id":"wallet-1","name":"Wallet 1","tronAddress":"TKgYEz1234567890abcdefNCYi","evmAddress":"0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266","createdAt":"2026-12-07T00:00:00.000"}]';
      final parsed = MultiWalletService.parseWalletList(raw);
      expect(parsed.length, 1);
      expect(parsed.first.id, entry.id);
      expect(parsed.first.name, entry.name);
      expect(parsed.first.tronAddress, entry.tronAddress);
      expect(parsed.first.evmAddress, entry.evmAddress);
    });

    test('parseWalletList: toota JSON ya aadhi entry skip hoti hai', () {
      expect(MultiWalletService.parseWalletList(null), isEmpty);
      expect(MultiWalletService.parseWalletList(''), isEmpty);
      expect(MultiWalletService.parseWalletList('not json'), isEmpty);
      expect(MultiWalletService.parseWalletList('[]'), isEmpty);
      // Aadhi entry (address khaali) skip hoti hai.
      expect(
        MultiWalletService.parseWalletList(
          '[{"id":"x","name":"X","tronAddress":"","evmAddress":"0x123"}]',
        ),
        isEmpty,
      );
    });

    test('previewEntry: sahi phrase se Tron + EVM address bante hain', () {
      final entry = MultiWalletService.previewEntry(
        id: 'wallet-1',
        mnemonic: _mnemonic1,
        name: 'Wallet 1',
        createdAt: '2026-12-07T00:00:00.000',
      );
      expect(entry.tronAddress.startsWith('T'), isTrue);
      expect(entry.tronAddress.length, 34);
      // 'abandon ... about' (BIP39 vector) ka EVM address, path
      // m/44'/60'/0'/0/0 — wahi derivation jo app real wallets ke
      // liye use karta hai (deriveEthereumFromMnemonic). Hardhat #0
      // (0xf39F...) 'test test ... junk' phrase ka hai, iska nahi.
      expect(
        entry.evmAddress,
        '0x9858EfFD232B4033E47d90003D41EC34EcaEda94',
      );
    });

    test('previewEntry: galat phrase throw karta hai', () {
      expect(
        () => MultiWalletService.previewEntry(
          id: 'wallet-1',
          mnemonic: 'hello world',
          name: 'Wallet 1',
          createdAt: '2026-12-07T00:00:00.000',
        ),
        throwsException,
      );
    });
  });

  group('MultiWalletService — storage', () {
    test('addWallet: wallet add hota hai, active hota hai, legacy mirror banta hai',
        () async {
      final service = MultiWalletService();
      final entry = await service.addWallet(mnemonic: _mnemonic1);
      expect(entry.name, 'Wallet 1');
      expect(entry.tronAddress.startsWith('T'), isTrue);
      final list = await service.listWallets();
      expect(list.length, 1);
      expect(await service.activeWalletId(), entry.id);
      // Legacy keys me mirror — purana code bina change ke chalega.
      expect(secure[WalletService.mnemonicKey], _mnemonic1);
      expect(secure[WalletService.addressKey], entry.tronAddress);
      expect(secure[WalletService.privateKeyKey], isNotEmpty);
    });

    test('addWallet: dusra wallet "Wallet 2" banta hai', () async {
      final service = MultiWalletService();
      await service.addWallet(mnemonic: _mnemonic1);
      final second = await service.addWallet(mnemonic: _mnemonic2);
      expect(second.name, 'Wallet 2');
      expect(second.tronAddress, isNot(_mnemonic1));
      final list = await service.listWallets();
      expect(list.length, 2);
      expect(await service.activeWalletId(), second.id);
    });

    test('addWallet: duplicate address throw karta hai', () async {
      final service = MultiWalletService();
      await service.addWallet(mnemonic: _mnemonic1);
      expect(
        () => service.addWallet(mnemonic: _mnemonic1),
        throwsException,
      );
      expect((await service.listWallets()).length, 1);
    });

    test('addWallet: galat phrase throw karta hai', () async {
      final service = MultiWalletService();
      expect(
        () => service.addWallet(mnemonic: 'hello world'),
        throwsException,
      );
      expect(await service.listWallets(), isEmpty);
    });

    test('switchWallet: mirror + active id badalte hain', () async {
      final service = MultiWalletService();
      final first = await service.addWallet(mnemonic: _mnemonic1);
      final second = await service.addWallet(mnemonic: _mnemonic2);
      expect(await service.activeWalletId(), second.id);
      await service.switchWallet(first.id);
      expect(await service.activeWalletId(), first.id);
      expect(secure[WalletService.addressKey], first.tronAddress);
      expect(secure[WalletService.mnemonicKey], _mnemonic1);
    });

    test('renameWallet: naam badalta hai, khaali naam ignore hota hai',
        () async {
      final service = MultiWalletService();
      final entry = await service.addWallet(mnemonic: _mnemonic1);
      await service.renameWallet(entry.id, '  My Main  ');
      expect((await service.listWallets()).first.name, 'My Main');
      await service.renameWallet(entry.id, '   ');
      expect((await service.listWallets()).first.name, 'My Main');
    });

    test('deleteWallet: non-active delete par false, active delete par switch',
        () async {
      final service = MultiWalletService();
      final first = await service.addWallet(mnemonic: _mnemonic1);
      final second = await service.addWallet(mnemonic: _mnemonic2);
      // second active hai — first delete karo.
      final deletedNonActive = await service.deleteWallet(first.id);
      expect(deletedNonActive, isFalse);
      expect((await service.listWallets()).length, 1);
      expect(await service.activeWalletId(), second.id);
      // Aakhri wallet delete karo — true + legacy keys saaf.
      final deletedLast = await service.deleteWallet(second.id);
      expect(deletedLast, isTrue);
      expect(await service.listWallets(), isEmpty);
      expect(secure[WalletService.mnemonicKey], isNull);
      expect(secure[WalletService.addressKey], isNull);
    });

    test('deleteWallet: active delete par pehla bacha wallet active hota hai',
        () async {
      final service = MultiWalletService();
      final first = await service.addWallet(mnemonic: _mnemonic1);
      final second = await service.addWallet(mnemonic: _mnemonic2);
      expect(await service.activeWalletId(), second.id);
      final noneLeft = await service.deleteWallet(second.id);
      expect(noneLeft, isFalse);
      expect(await service.activeWalletId(), first.id);
      expect(secure[WalletService.addressKey], first.tronAddress);
    });

    test('ensureMigrated: purana single wallet "Wallet 1" ban jata hai',
        () async {
      // Purana app: sirf legacy keys hain, koi list nahi.
      secure[WalletService.mnemonicKey] = _mnemonic1;
      secure[WalletService.createdAtKey] = '2026-11-20T00:00:00.000';
      final service = MultiWalletService();
      await service.ensureMigrated();
      final list = await service.listWallets();
      expect(list.length, 1);
      expect(list.first.id, 'wallet-1');
      expect(list.first.name, 'Wallet 1');
      expect(list.first.tronAddress.startsWith('T'), isTrue);
      expect(await service.activeWalletId(), 'wallet-1');
      // Dobara chalao — duplicate nahi banta.
      await service.ensureMigrated();
      expect((await service.listWallets()).length, 1);
    });

    test('ensureMigrated: koi legacy wallet nahi to kuch nahi karta',
        () async {
      final service = MultiWalletService();
      await service.ensureMigrated();
      expect(await service.listWallets(), isEmpty);
      expect(await service.activeWalletId(), isNull);
    });
  });
}
