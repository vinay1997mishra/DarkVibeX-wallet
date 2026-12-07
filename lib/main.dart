// VybeD Wallet — starter app for Vinay.
// USDT (TRC20) on Tron. Default network: Mainnet (see lib/config.dart).

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import 'screens/buy_screen.dart';
import 'screens/app_lock_screen.dart';
import 'screens/create_wallet_screen.dart';
import 'screens/import_wallet_screen.dart';
import 'screens/main_screen.dart';
import 'screens/owner_login_screen.dart';
import 'services/buy_link.dart';
import 'services/inactivity_service.dart';
import 'services/multi_wallet_service.dart';
import 'services/seed_backup_service.dart';
import 'services/two_factor_service.dart';
import 'services/wallet_service.dart';
import 'widgets/secret_owner_tap.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // Navigator key — WalletGate buy link se BuyScreen khol sake.
  static final navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VybeD Wallet',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF26A17B), // Tether green
        ),
        useMaterial3: true,
      ),
      home: const WalletGate(),
    );
  }
}

/// Decides the first screen: Home if a wallet is saved, otherwise
/// a welcome screen with Create / Import.
class WalletGate extends StatefulWidget {
  const WalletGate({super.key});

  @override
  State<WalletGate> createState() => _WalletGateState();
}

class _WalletGateState extends State<WalletGate>
    with WidgetsBindingObserver {
  final _walletService = WalletService();
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  bool? _hasWallet;
  bool _twoFactorLocked = false;
  DateTime? _backgroundedAt;

  /// Buy link se aaye options — wallet banne se pehle link aaye to
  /// yahan save rehta hai, wallet ready hote hi Buy screen khulti hai.
  BuyLinkParams? _pendingBuyParams;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkWallet();
    _listenBuyLinks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSubscription?.cancel();
    super.dispose();
  }

  /// Background/resume: screen se hatne (background) ke baad 15 min tak
  /// chalega — 15 min ke andar wapas aaye to 2FA nahi, uske baad 2FA.
  /// Kill/swipe ke baad dobara khula to cold start gate lagta hai.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _backgroundedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      _maybeRelockAfterBackground();
    }
  }

  Future<void> _maybeRelockAfterBackground() async {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (backgroundedAt == null) return;
    if (_hasWallet != true || _twoFactorLocked) return;
    if (DateTime.now().difference(backgroundedAt) <=
        const Duration(minutes: 15)) {
      return;
    }
    if (!await TwoFactorService().isEnabled()) return;
    if (!mounted) return;
    setState(() => _twoFactorLocked = true);
  }

  /// Shareable buy link suno: darkvibex-wallet://buy?country=IN&...
  /// (app khula ho ya link se khula ho — dono). Native intent-filter
  /// (AndroidManifest / Info.plist) lagne ke baad hi link app tak
  /// pahunchega — README me snippet hai.
  Future<void> _listenBuyLinks() async {
    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) _handleBuyLink(initial);
    } catch (_) {
      // Deep link support na ho to app normal khulta hai.
    }
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleBuyLink,
      onError: (_) {},
    );
  }

  void _handleBuyLink(Uri uri) {
    final params = BuyLink.parse(uri);
    if (params == null) return;
    if (_hasWallet == true) {
      _openBuy(params);
    } else {
      // Wallet abhi nahi hai — pehle wallet banao/import karo, phir
      // Buy screen khud khul jayegi.
      _pendingBuyParams = params;
    }
  }

  /// Buy deep link (darkvibex-wallet://buy?...) — Buy Coming Soon hai
  /// (Mr. Wrong, 2026-12-07), isliye link se bhi Coming Soon screen
  /// khulti hai. Transak flow nahi chalta.
  Future<void> _openBuy(BuyLinkParams params) async {
    final navigator = MyApp.navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) => const BuyScreen(),
      ),
    );
  }

  /// App lock khula — Home dikhao. Buy link pending ho to ab kholo.
  void _unlockApp() {
    setState(() => _twoFactorLocked = false);
    final pending = _pendingBuyParams;
    if (pending != null) {
      _pendingBuyParams = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openBuy(pending));
    }
  }

  /// 2-month inactivity check: app 2 months tak open nahi hua to auto
  /// signout karo. Logout date record hoti hai (seed-backup 3-month
  /// window), phir saare wallets phone se hat-te hain. Recovery wallet
  /// aur owner PIN ko nahi chhedta.
  Future<void> _inactivityCheck() async {
    final hasWallet = await _walletService.hasWallet();
    if (!hasWallet) {
      await InactivityService().recordOpen();
      return;
    }
    if (!await InactivityService().isInactive()) {
      await InactivityService().recordOpen();
      return;
    }
    await SeedBackupService().recordLogout();
    await MultiWalletService().deleteAllWallets();
    await _walletService.deleteWallet();
  }

  Future<void> _checkWallet() async {
    // 1) 2-month inactivity: app 2 months tak open nahi hua to auto
    //    signout — saare wallets phone se hatao, login ab sirf seed se.
    await _inactivityCheck();
    // 2) Pehle multi-wallet migration: purana single wallet (agar hai)
    // wallet list me aa jata hai — phir hasWallet check karo.
    await MultiWalletService().ensureMigrated();
    final hasWallet = await _walletService.hasWallet();
    if (!mounted) return;
    // 3) 2FA on ho to har app open par code maango (ek baar nahi) —
    //    Cloudflare/Oracle jaisa. Kill/swipe ke baad dobara khula to
    //    bhi yahi gate lagta hai (cold start).
    final twoFactorLocked =
        hasWallet && await TwoFactorService().isEnabled();
    setState(() {
      _hasWallet = hasWallet;
      _twoFactorLocked = twoFactorLocked;
    });
    // Wallet ready + buy link pending ho to Buy screen kholo — lock
    // khula ho tabhi (locked ho to unlock ke baad khulega).
    final pending = _pendingBuyParams;
    if (hasWallet && pending != null && !twoFactorLocked) {
      _pendingBuyParams = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openBuy(pending));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasWallet = _hasWallet;
    if (hasWallet == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (hasWallet) {
      // 2FA on ho to har app open par pehle code maango — Home tabhi
      // khulta hai jab code sahi ho (ya seed se 2FA band ho).
      if (_twoFactorLocked) {
        return AppLockScreen(onUnlocked: _unlockApp);
      }
      // Wallet saved hai to seedha Home + Me tabs — user login sirf seed se
      // hota hai (create/import). Bina seed ke user login nahi hota.
      // Sirf OWNER bina seed ke login kar sakta hai: version text par
      // 7 baar tap se hidden owner login khulta hai, phir PIN/biometric
      // se owner area khulta hai (OwnerLoginScreen dekho).
      return MainScreen(onWalletDeleted: _checkWallet);
    }
    return WelcomeScreen(onWalletReady: _checkWallet);
  }
}

class WelcomeScreen extends StatelessWidget {
  final VoidCallback onWalletReady;

  const WelcomeScreen({super.key, required this.onWalletReady});

  Future<void> _open(BuildContext context, Widget screen) async {
    final ready = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => screen),
    );
    if (ready == true) onWalletReady();
  }

  void _openOwnerLogin(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OwnerLoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.account_balance_wallet,
                  size: 72, color: Colors.teal),
              const SizedBox(height: 16),
              const Text(
                'VybeD Wallet',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Send and receive USDT (TRC20).\nReal money — always double-check the address before sending.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.grey),
              ),
              const SizedBox(height: 40),
              ElevatedButton(
                onPressed: () => _open(context, const CreateWalletScreen()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('Create a new wallet',
                    style: TextStyle(fontSize: 18)),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _open(context, const ImportWalletScreen()),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('Import an existing wallet',
                    style: TextStyle(fontSize: 18)),
              ),
              const SizedBox(height: 40),
              // Version — chhota grey text. Owner login ka secret
              // trigger: is par 7 baar tap karo (5 second ke andar).
              Center(
                child: SecretOwnerTapDetector(
                  onTriggered: () => _openOwnerLogin(context),
                  child: const Text(
                    'Version 0.1.0',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
