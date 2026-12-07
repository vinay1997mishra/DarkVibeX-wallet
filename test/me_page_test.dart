// Me page tests — profile name + DP (local only), Me navigation,
// Terms & Conditions and Privacy Policy screens.
// Run with: flutter test
// No network, no real money, no uploads.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usdt_wallet_app/screens/main_screen.dart';
import 'package:usdt_wallet_app/screens/me_screen.dart';
import 'package:usdt_wallet_app/services/profile_service.dart';
import 'package:usdt_wallet_app/services/seed_backup_service.dart';
import 'package:usdt_wallet_app/services/wallet_service.dart';

/// Fake gallery picker — returns a prepared file, or null (cancelled).
class _FakePicker implements ProfileImagePicker {
  XFile? next;
  int calls = 0;

  @override
  Future<XFile?> pickImage() async {
    calls++;
    return next;
  }
}

/// Secure storage values for tests (key -> stored string). Empty by
/// default — reads return null, like a phone with no wallet saved.
/// The MainScreen test fills in a test wallet (mnemonic + address) so
/// HomeScreen can load without throwing "No wallet found".
final Map<String, String> _secureValues = {};

/// Secure storage (flutter_secure_storage) has no platform side in tests —
/// answer its channel calls from [_secureValues] so WalletService
/// reads/writes work.
void _mockSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (MethodCall call) async {
      if (call.method == 'read') {
        final args = call.arguments;
        if (args is Map) {
          final key = args['key'];
          if (key is String) return _secureValues[key];
        }
      }
      return null;
    },
  );
}

void main() {
  setUpAll(_mockSecureStorage);

  group('ProfileService (name)', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('me_name_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ProfileService service() => ProfileService(documentsDir: tempDir);

    test('default name is My Wallet when nothing is saved', () async {
      expect(await service().getName(), ProfileService.defaultName);
    });

    test('setName / getName round-trip, trimmed', () async {
      final s = service();
      await s.setName('  Vinay  ');
      expect(await s.getName(), 'Vinay');
    });

    test('empty name clears back to default', () async {
      final s = service();
      await s.setName('Vinay');
      await s.setName('   ');
      expect(await s.getName(), ProfileService.defaultName);
    });
  });

  group('ProfileService (display picture)', () {
    late Directory tempDir;
    late _FakePicker picker;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('me_dp_test_');
      picker = _FakePicker();
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ProfileService service() => ProfileService(
          documentsDir: tempDir,
          imagePicker: picker,
        );

    // A tiny valid PNG (1x1 pixel) as the "picked" gallery image.
    Future<File> pickedFile() async {
      final file = File('${tempDir.path}/picked.png');
      await file.writeAsBytes([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
      ]);
      return file;
    }

    test('no DP at first', () async {
      expect(await service().getDpPath(), isNull);
    });

    test('pick saves a local copy and getDpPath returns it', () async {
      final s = service();
      final picked = await pickedFile();
      picker.next = XFile(picked.path);
      final saved = await s.pickAndSaveDp();
      expect(saved, isNotNull);
      expect(saved, contains('profile_dp.jpg'));
      expect(await File(saved!).exists(), isTrue);
      expect(await s.getDpPath(), saved);
      // The saved copy is inside the app documents dir, not the
      // gallery path — the DP never leaves the phone.
      expect(saved, startsWith(tempDir.path));
      expect(saved, isNot(picked.path));
    });

    test('picker cancelled (null) changes nothing', () async {
      final s = service();
      picker.next = null;
      expect(await s.pickAndSaveDp(), isNull);
      expect(await s.getDpPath(), isNull);
      expect(picker.calls, 1);
    });

    test('removeDp deletes the file and clears the path', () async {
      final s = service();
      final picked = await pickedFile();
      picker.next = XFile(picked.path);
      final saved = await s.pickAndSaveDp();
      expect(saved, isNotNull);
      await s.removeDp();
      expect(await s.getDpPath(), isNull);
      expect(await File(saved!).exists(), isFalse);
    });
  });

  group('MeScreen (widget)', () {
    late Directory tempDir;
    late _FakePicker picker;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('me_screen_test_');
      picker = _FakePicker();
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ProfileService service() => ProfileService(
          documentsDir: tempDir,
          imagePicker: picker,
        );

    Future<void> pumpMe(
      WidgetTester tester, {
      void Function()? onDeleted,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MeScreen(
            onWalletDeleted: onDeleted ?? () {},
            profileService: service(),
            seedBackupService:
                SeedBackupService(store: MemorySeedBackupStore()),
            addressLoader: () async => 'TKgYEz1234567890abcdefNCYi',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows default name, short address and settings',
        (tester) async {
      await pumpMe(tester);
      expect(find.text('My Wallet'), findsOneWidget);
      // Address is shortened: first 6 + ... + last 4.
      expect(find.text('TKgYEz...NCYi'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('My Wallets'), findsOneWidget);
      expect(find.text('Network'), findsOneWidget);
      expect(find.text('Delete wallet'), findsOneWidget);
      // Default avatar (no DP yet) — person icon, no FileImage.
      final avatar =
          tester.widget<CircleAvatar>(find.byKey(const Key('dpAvatar')));
      expect(avatar.backgroundImage, isNull);
      // Legal section is below the fold — the ListView builds it lazily,
      // so scroll it into view before asserting.
      await tester.scrollUntilVisible(
          find.text('Terms & Conditions'), 100);
      expect(find.text('Terms & Conditions'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Privacy Policy'), 100);
      expect(find.text('Privacy Policy'), findsOneWidget);
    });

    testWidgets('shows save seed phrase tile in the middle',
        (tester) async {
      await pumpMe(tester);
      expect(find.text('Save seed phrase'), findsOneWidget);
    });

    testWidgets('shows two-factor authentication tile, off by default',
        (tester) async {
      await pumpMe(tester);
      expect(find.text('Two-factor authentication'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
    });

    testWidgets('edit name dialog saves and shows the new name',
        (tester) async {
      await pumpMe(tester);
      await tester.tap(find.byKey(const Key('editNameButton')));
      await tester.pumpAndSettle();
      expect(find.text('Your name'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Vinay');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Vinay'), findsOneWidget);
      expect(find.text('My Wallet'), findsNothing);
      // Saved locally — a fresh service reads the same name back.
      expect(await service().getName(), 'Vinay');
    });

    testWidgets('tapping the avatar picks a DP and shows it',
        (tester) async {
      // A tiny valid PNG (1x1 pixel) — FileImage decodes it on paint.
      // Real file I/O needs the REAL async zone: the fake async zone
      // of testWidgets never completes dart:io Futures, so writing the
      // picked file here would hang the test forever.
      late final File picked;
      await tester.runAsync(() async {
        picked = File('${tempDir.path}/picked.png');
        await picked.writeAsBytes([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
          0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
          0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
          0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
          0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
          0x42, 0x60, 0x82,
        ]);
      });
      picker.next = XFile(picked.path);
      await pumpMe(tester);
      await tester.tap(find.byKey(const Key('dpAvatar')));
      // The pick copies the file (real I/O) — give the real event loop
      // a moment to finish it, then render. Bounded pumps, NOT
      // pumpAndSettle: the avatar's real file image never lets
      // pumpAndSettle settle.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final avatar =
          tester.widget<CircleAvatar>(find.byKey(const Key('dpAvatar')));
      expect(avatar.backgroundImage, isA<FileImage>());
      expect(find.text('Photo updated'), findsOneWidget);
    });

    testWidgets('Terms & Conditions opens and shows the seed-backup notice',
        (tester) async {
      await pumpMe(tester);
      await tester.scrollUntilVisible(
          find.text('Terms & Conditions'), 100);
      // scrollUntilVisible stops as soon as ANY part shows — the tile's
      // centre can still sit below the viewport, so drag the list up
      // until the whole tile is on screen, then tap it (Privacy test
      // wala pattern — Settings card ab lamba hai: 3 naye tiles).
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terms & Conditions'));
      await tester.pumpAndSettle();
      expect(find.text('Terms & Conditions'), findsWidgets);
      // Verbatim seed-backup notice from SeedBackupPolicy — it lives
      // under section 3, below the fold of the Terms screen's ListView,
      // so scroll it into view before asserting.
      await tester.scrollUntilVisible(
          find.textContaining('Your seed backup is saved'), 100);
      expect(
        find.textContaining('Your seed backup is saved'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.textContaining('0.09%'), 100);
      expect(find.textContaining('0.09%'), findsOneWidget);
    });

    testWidgets('Privacy Policy opens', (tester) async {
      await pumpMe(tester);
      await tester.scrollUntilVisible(find.text('Privacy Policy'), 100);
      // scrollUntilVisible stops as soon as ANY part shows — the tile's
      // centre can still sit below the viewport (y=616), so drag the
      // list up until the whole tile is on screen, then tap it.
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.text('Privacy Policy'), findsWidgets);
      await tester.scrollUntilVisible(
          find.textContaining('No account, no email'), 100);
      expect(find.textContaining('No account, no email'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.textContaining('never uploaded'), 100);
      expect(find.textContaining('never uploaded'), findsOneWidget);
    });

    testWidgets('Delete wallet: Cancel keeps the wallet', (tester) async {
      var deleted = false;
      await pumpMe(tester, onDeleted: () => deleted = true);
      // 'Delete wallet' tile Settings card ke neeche hai — pehle scroll
      // karke poora dikhao, warna tap viewport ke bahar miss hota hai.
      await tester.scrollUntilVisible(find.text('Delete wallet'), 100);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Delete wallet?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Delete wallet?'), findsNothing);
      expect(deleted, isFalse);
    });

    testWidgets('Delete wallet: Delete calls onWalletDeleted',
        (tester) async {
      var deleted = false;
      await pumpMe(tester, onDeleted: () => deleted = true);
      await tester.scrollUntilVisible(find.text('Delete wallet'), 100);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete wallet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
    });

    testWidgets(
        'Delete wallet: seed page shows 12 words, Delete calls onWalletDeleted',
        (tester) async {
      var deleted = false;
      // Active wallet ki seed mock me rakho — tabhi delete PAGE khulta
      // hai (bina seed ke purana dialog khulta hai).
      _secureValues[WalletService.mnemonicKey] = 'abandon abandon abandon '
          'abandon abandon abandon abandon abandon abandon abandon abandon '
          'about';
      await pumpMe(tester, onDeleted: () => deleted = true);
      await tester.scrollUntilVisible(find.text('Delete wallet'), 100);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete wallet'));
      await tester.pumpAndSettle();
      // Delete page khula — 12 words + check line + Copy dikhte hain.
      expect(find.text('Check your 12 seeds before deleting.'),
          findsOneWidget);
      expect(find.text('1. abandon'), findsOneWidget);
      expect(find.text('12. about'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Seed phrase copied'), findsOneWidget);
      // Page ka Delete button waise hi (red "Delete") — tap par aakhri
      // confirm, phir delete.
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete forever?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
    });

    testWidgets('Delete wallet: seed page back keeps the wallet',
        (tester) async {
      var deleted = false;
      _secureValues[WalletService.mnemonicKey] = 'abandon abandon abandon '
          'abandon abandon abandon abandon abandon abandon abandon abandon '
          'about';
      await pumpMe(tester, onDeleted: () => deleted = true);
      await tester.scrollUntilVisible(find.text('Delete wallet'), 100);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Check your 12 seeds before deleting.'),
          findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(deleted, isFalse);
      expect(find.text('Delete wallet'), findsOneWidget);
    });
  });

  group('MainScreen navigation (Home <-> Me)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      // A saved test wallet so HomeScreen can load: without a mnemonic
      // its _loadAll throws "No wallet found" outside try/catch.
      // Standard BIP39 test mnemonic — derivation is local, no network.
      _secureValues.clear();
      _secureValues[WalletService.mnemonicKey] = 'abandon abandon abandon '
          'abandon abandon abandon abandon abandon abandon abandon abandon '
          'about';
      _secureValues[WalletService.addressKey] =
          'TKgYEz1234567890abcdefNCYi';
    });

    testWidgets('bottom navigation switches between Home and Me',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MainScreen(onWalletDeleted: () {}),
        ),
      );
      // Home loads (balances fail offline in tests -> error state, no
      // network). Manual pumps only: Home runs a 30s periodic timer,
      // which would never let pumpAndSettle settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('VybeD Wallet'), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);

      // Me tab.
      await tester.tap(find.byIcon(Icons.person));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Settings'), findsOneWidget);
      // Legal section is below the fold — scroll it into view.
      await tester.scrollUntilVisible(
          find.text('Terms & Conditions'), 100);
      expect(find.text('Terms & Conditions'), findsOneWidget);

      // Back to Home tab (Me stays mounted in the IndexedStack but
      // offstage, so its texts are no longer found).
      await tester.tap(find.byIcon(Icons.home));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('VybeD Wallet'), findsOneWidget);
      expect(find.text('Terms & Conditions'), findsNothing);
    });
  });
}
