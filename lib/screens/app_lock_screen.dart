// App lock screen — 2FA on hone par har app open par dikhta hai
// (Cloudflare/Oracle jaisa — har baar code, ek baar nahi).
//
//   - Cold start (app kill/swipe ke baad dobara khula) par bhi yahi
//     screen aati hai — WalletGate 2FA on dekhte hi lock kar deta hai.
//   - Background se 15 min ke baad wapas aane par bhi yahi screen
//     aati hai (15 min ke andar wapas aaye to nahi — WalletGate dekho).
//   - Authenticator kho jaye to seed phrase se 2FA band karke andar
//     jaya ja sakta hai — seed ACTIVE wallet se match honi chahiye
//     (derive karke stored address se milao). Galat seed se nahi khulta.

import 'package:bip39/bip39.dart' as bip39;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/two_factor_service.dart';
import '../services/wallet_service.dart';

class AppLockScreen extends StatefulWidget {
  /// 2FA verify hone (ya seed se band hone) par — Home kholo.
  final VoidCallback onUnlocked;

  const AppLockScreen({super.key, required this.onUnlocked});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  final _twoFactor = TwoFactorService();
  final _codeController = TextEditingController();
  final _seedController = TextEditingController();

  bool _busy = false;
  bool _showSeedReset = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    _seedController.dispose();
    super.dispose();
  }

  Future<void> _verifyCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await _twoFactor.verify(_codeController.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onUnlocked();
    } else {
      setState(() => _error = 'Wrong code. Try again.');
    }
  }

  /// Seed se 2FA band karo — authenticator kho gaya ho to ek hi rasta.
  /// Seed ACTIVE wallet ki honi chahiye (address match zaroori hai).
  Future<void> _resetWithSeed() async {
    if (_busy) return;
    final clean = _seedController.text.trim().split(RegExp(r'\s+')).join(' ');
    if (clean.isEmpty || !bip39.validateMnemonic(clean)) {
      setState(() => _error = 'This seed phrase is wrong. Check the 12 words again.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final derived = WalletService.deriveFromMnemonic(clean);
      final storedAddress = await WalletService().getAddress();
      if (storedAddress == null || storedAddress != derived.address) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = 'This seed phrase does not match this wallet.';
        });
        return;
      }
      await _twoFactor.disable();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not verify the seed phrase. Try again.';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('VybeD Wallet')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock, size: 56, color: Colors.teal),
            const SizedBox(height: 16),
            const Text(
              'Two-factor authentication is on. Enter the 6-digit code '
              'from your authenticator app.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _codeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: '6-digit code',
                border: OutlineInputBorder(),
                counterText: '',
              ),
              onSubmitted: (_) => _verifyCode(),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (_error != null) const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _busy ? null : _verifyCode,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: const Text('Unlock', style: TextStyle(fontSize: 18)),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _showSeedReset = !_showSeedReset;
                        _error = null;
                      }),
              child: const Text('Lost your authenticator?'),
            ),
            if (_showSeedReset) ...[
              const SizedBox(height: 8),
              const Text(
                'Enter the 12 words of this wallet to turn off '
                'two-factor authentication.',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _seedController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '12 words',
                  hintText: 'word1 word2 word3 ...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : _resetWithSeed,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Turn off 2FA & unlock'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
