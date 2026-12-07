// Me page: profile (name + display picture), settings, legal.
//
// The wallet's home page stays the single place for balances and
// sending money; everything about "me" lives here.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../config.dart';
import '../services/multi_wallet_service.dart';
import '../services/profile_service.dart';
import '../services/seed_backup_service.dart';
import '../services/two_factor_service.dart';
import '../services/wallet_service.dart';
import '../utils/format.dart';
import 'delete_wallet_screen.dart';
import 'privacy_policy_screen.dart';
import 'terms_screen.dart';
import 'wallets_screen.dart';

class MeScreen extends StatefulWidget {
  final VoidCallback onWalletDeleted;

  /// Test overrides — production code leaves them null.
  final ProfileService? profileService;
  final SeedBackupService? seedBackupService;
  final Future<String?> Function()? addressLoader;

  const MeScreen({
    super.key,
    required this.onWalletDeleted,
    this.profileService,
    this.seedBackupService,
    this.addressLoader,
  });

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  ProfileService get _profile =>
      widget.profileService ?? ProfileService();
  SeedBackupService get _seedBackup =>
      widget.seedBackupService ?? SeedBackupService();
  Future<String?> Function() get _loadAddress =>
      widget.addressLoader ?? () => WalletService().getAddress();

  String _name = ProfileService.defaultName;
  String? _dpPath;
  String? _address;
  bool _loading = true;

  // ---- Save seed phrase (inline, bich me — pura page nahi khulta) ----
  bool _seedExpanded = false;
  bool _seedLoading = false;
  String? _seedPhrase;
  String? _seedError;

  // ---- Two-factor authentication (TOTP, optional) ----
  bool _twoFactorExpanded = false;
  bool _twoFactorEnabled = false;
  bool _twoFactorBusy = false;
  String? _twoFactorSetupSecret;
  String? _twoFactorError;
  final _twoFactorSetupCodeController = TextEditingController();
  final _twoFactorDisableCodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final name = await _profile.getName();
    final dpPath = await _profile.getDpPath();
    final address = await _loadAddress();
    final twoFactorEnabled = await TwoFactorService().isEnabled();
    if (!mounted) return;
    setState(() {
      _name = name;
      _dpPath = dpPath;
      _address = address;
      _twoFactorEnabled = twoFactorEnabled;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _twoFactorSetupCodeController.dispose();
    _twoFactorDisableCodeController.dispose();
    super.dispose();
  }

  Future<void> _pickDp() async {
    try {
      final path = await _profile.pickAndSaveDp();
      if (path == null || !mounted) return; // User cancelled the picker.
      setState(() => _dpPath = path);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Photo updated')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not pick a photo')),
      );
    }
  }

  Future<void> _editName() async {
    final controller = TextEditingController(text: _name);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Enter your name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    await _profile.setName(controller.text);
    if (!mounted) return;
    setState(() => _name = controller.text.trim().isEmpty
        ? ProfileService.defaultName
        : controller.text.trim());
  }

  Future<void> _openWallets() async {
    final result = await Navigator.of(context).push<dynamic>(
      MaterialPageRoute(builder: (_) => const WalletsScreen()),
    );
    if (!mounted) return;
    if (result == 'deleted-all') {
      widget.onWalletDeleted();
    } else if (result == true) {
      await _loadProfile();
    }
  }

  List<String> get _seedWords =>
      _seedPhrase == null ? const [] : _seedPhrase!.split(' ');

  /// Seed phrase dikhao/chhupao — INLINE, yahin bich me (pura page
  /// nahi khulta). Seed sirf tap karne par load hoti hai (lazy).
  Future<void> _toggleSeed() async {
    if (_seedExpanded) {
      setState(() => _seedExpanded = false);
      return;
    }
    setState(() {
      _seedExpanded = true;
      _seedLoading = _seedPhrase == null && _seedError == null;
    });
    if (_seedPhrase != null || _seedError != null) return;
    try {
      final mnemonic = await WalletService().getMnemonic();
      if (!mounted) return;
      setState(() {
        _seedPhrase = mnemonic;
        _seedLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _seedError = 'Could not load your seed phrase.';
        _seedLoading = false;
      });
    }
  }

  void _copySeed() {
    final phrase = _seedPhrase;
    if (phrase == null) return;
    Clipboard.setData(ClipboardData(text: phrase));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Seed phrase copied')),
    );
  }

  /// Seed section — 12 words + company se saved seed kaise milegi.
  /// Policy ke jumle SeedBackupPolicy ke constants se aate hain (haath
  /// se dobara type nahi — wording kabhi alag na ho), uske baad Mr.
  /// Wrong ke FINAL 2 jumle (3 months save + claim na hua to nahi milegi).
  Widget _seedSection() {
    final companyLines = <String>[
      ...SeedBackupPolicy.ruleLines.take(4),
      'Your seed stays saved for an extra 3 months from the date the wallet is closed (logout/delete).',
      'If you do not claim it within 3 months, the company will not be able to provide the seed.',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_seedLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_seedError != null)
            Text(_seedError!, style: const TextStyle(color: Colors.red))
          else if (_seedPhrase != null) ...[
            const Text(
              'Never share these 12 words with anyone. Anyone with these words can take your money.',
              style: TextStyle(fontSize: 13, color: Colors.red),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _seedWords.length; i++)
                  Chip(
                    label: Text('${i + 1}. ${_seedWords[i]}'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _copySeed,
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Saved seed from the company (owner):',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 6),
            for (final line in companyLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('\u2022 ', style: TextStyle(fontSize: 13)),
                    Expanded(
                      child: Text(
                        line,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  void _toggleTwoFactor() {
    setState(() {
      _twoFactorExpanded = !_twoFactorExpanded;
      _twoFactorError = null;
    });
  }

  Future<void> _startTwoFactorSetup() async {
    setState(() => _twoFactorBusy = true);
    final secret = await TwoFactorService().setupNewSecret();
    if (!mounted) return;
    setState(() {
      _twoFactorSetupSecret = secret;
      _twoFactorBusy = false;
      _twoFactorError = null;
    });
  }

  void _cancelTwoFactorSetup() {
    setState(() {
      _twoFactorSetupSecret = null;
      _twoFactorError = null;
    });
    _twoFactorSetupCodeController.clear();
  }

  Future<void> _confirmTwoFactorSetup() async {
    final secret = _twoFactorSetupSecret;
    if (secret == null) return;
    setState(() {
      _twoFactorBusy = true;
      _twoFactorError = null;
    });
    final ok = TwoFactorService.verifyCodeForSecret(
      secret,
      _twoFactorSetupCodeController.text.trim(),
      DateTime.now(),
    );
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _twoFactorBusy = false;
        _twoFactorError = 'Wrong code. Try again.';
      });
      return;
    }
    await TwoFactorService().confirmEnabled();
    _twoFactorSetupCodeController.clear();
    if (!mounted) return;
    setState(() {
      _twoFactorBusy = false;
      _twoFactorEnabled = true;
      _twoFactorSetupSecret = null;
    });
  }

  Future<void> _disableTwoFactor() async {
    setState(() {
      _twoFactorBusy = true;
      _twoFactorError = null;
    });
    final ok = await TwoFactorService().verify(
      _twoFactorDisableCodeController.text.trim(),
    );
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _twoFactorBusy = false;
        _twoFactorError = 'Wrong code. Try again.';
      });
      return;
    }
    await TwoFactorService().disable();
    _twoFactorDisableCodeController.clear();
    if (!mounted) return;
    setState(() {
      _twoFactorBusy = false;
      _twoFactorEnabled = false;
    });
  }

  /// 2FA section — inline, yahin bich me (pura page nahi khulta).
  /// On: PIN/biometric ke baad har baar 6-digit code (Cloudflare/
  /// Oracle jaisa). Off karne ke liye bhi code chahiye.
  Widget _twoFactorSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_twoFactorBusy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (!_twoFactorEnabled && _twoFactorSetupSecret == null) ...[
            const Text(
              'Owner login will ask for a 6-digit code from your authenticator app (Google Authenticator) after the PIN. No SMS, no email — everything stays on this phone.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _startTwoFactorSetup,
              icon: const Icon(Icons.security, size: 16),
              label: const Text('Turn on'),
            ),
          ] else if (!_twoFactorEnabled) ...[
            const Text(
              'Scan this code in your authenticator app, or type the secret by hand. Then enter the 6-digit code below to confirm.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: QrImageView(
                  data: TwoFactorService.otpauthUrl(_twoFactorSetupSecret!),
                  version: QrVersions.auto,
                  size: 180,
                ),
              ),
            ),
            const SizedBox(height: 8),
            SelectableText(
              _twoFactorSetupSecret!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _twoFactorSetupCodeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: '6-digit code',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            if (_twoFactorError != null) ...[
              const SizedBox(height: 6),
              Text(
                _twoFactorError!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                ElevatedButton(
                  onPressed: _confirmTwoFactorSetup,
                  child: const Text('Verify & turn on'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _cancelTwoFactorSetup,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else ...[
            const Text(
              'On — owner login will ask for a 6-digit code from your authenticator app after the PIN.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _twoFactorDisableCodeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: '6-digit code to turn off',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            if (_twoFactorError != null) ...[
              const SizedBox(height: 6),
              Text(
                _twoFactorError!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _disableTwoFactor,
              icon: const Icon(Icons.security, size: 16),
              label: const Text('Turn off'),
            ),
          ],
        ],
      ),
    );
  }

  /// Delete page (seed ke saath) kholo; seed na mile to purana dialog.
  /// True sirf jab user ne page par Delete confirm kiya ho.
  Future<bool?> _confirmDeleteWithSeed() async {
    String? mnemonic;
    try {
      mnemonic = await WalletService().getMnemonic();
    } catch (_) {
      mnemonic = null;
    }
    if (!mounted) return false;
    if (mnemonic != null && mnemonic.isNotEmpty) {
      final active = await MultiWalletService().activeWallet();
      final name = active?.name ?? 'wallet';
      if (!mounted) return false;
      return Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              DeleteWalletScreen(walletName: name, mnemonic: mnemonic!),
        ),
      );
    }
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete wallet?'),
        content: const Text(
          'This wallet will be deleted from this phone. Your money stays '
          'on the blockchain — you can restore it with your 12 words. '
          'Without the 12 words, your money will be lost forever.\n\n'
          'The real user can get the seed from the owner only within '
          '3 months AFTER wallet logout (3 months from the logout day, '
          'not from the wallet creation day); after that the owner will '
          'not give the seed to anyone, even if the seed is still saved '
          'on the server.\n\n'
          'Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteWallet() async {
    // Delete button tap par seed dikhane wala PAGE khulta hai — user
    // delete karne se pehle apne 12 words dekh/save kar le.
    final yes = await _confirmDeleteWithSeed();
    if (yes == true) {
      // Logout date record karo — delete se PEHLE. Isi din se
      // seed-backup recovery ki 3-month window shuru hoti hai
      // (logout day se 3 months, wallet creation day se nahi).
      await _seedBackup.recordLogout();
      // Active wallet delete karo (multi-wallet): aur wallets bache hon
      // to pehle wala active ho jata hai, aakhri delete hua to Welcome.
      final active = await MultiWalletService().activeWallet();
      if (active == null) {
        await WalletService().deleteWallet();
        widget.onWalletDeleted();
        return;
      }
      final noneLeft = await MultiWalletService().deleteWallet(active.id);
      if (!mounted) return;
      if (noneLeft) {
        widget.onWalletDeleted();
      } else {
        await _loadProfile();
      }
    }
  }

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Me')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // ---- Profile header ----
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: _pickDp,
                          child: Stack(
                            children: [
                              CircleAvatar(
                                key: const Key('dpAvatar'),
                                radius: 36,
                                backgroundColor: Colors.teal.withValues(alpha: 0.15),
                                backgroundImage: _dpPath != null
                                    ? FileImage(File(_dpPath!))
                                    : null,
                                child: _dpPath != null
                                    ? null
                                    : const Icon(
                                        Icons.person,
                                        size: 40,
                                        color: Colors.teal,
                                      ),
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.teal,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _name,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_address != null && _address!.isNotEmpty)
                                Text(
                                  shortAddress(_address!),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey,
                                  ),
                                ),
                              TextButton.icon(
                                onPressed: _pickDp,
                                icon: const Icon(Icons.photo_camera, size: 16),
                                label: const Text('Change photo'),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('editNameButton'),
                          icon: const Icon(Icons.edit),
                          tooltip: 'Edit name',
                          onPressed: _editName,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // ---- Settings ----
                const Text(
                  'Settings',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading:
                            const Icon(Icons.language, color: Colors.teal),
                        title: const Text('Network'),
                        subtitle: Text(TronConfig.networkName),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.account_balance_wallet,
                            color: Colors.teal),
                        title: const Text('My Wallets'),
                        subtitle: const Text(
                            'All your wallets in one place'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openWallets,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.key, color: Colors.teal),
                        title: const Text('Save seed phrase'),
                        subtitle: const Text(
                            'Your 12 words — write them on paper'),
                        trailing: Icon(_seedExpanded
                            ? Icons.expand_less
                            : Icons.expand_more),
                        onTap: _toggleSeed,
                      ),
                      if (_seedExpanded) _seedSection(),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.security,
                            color: Colors.teal),
                        title: const Text('Two-factor authentication'),
                        subtitle: Text(_twoFactorEnabled ? 'On' : 'Off'),
                        trailing: Icon(_twoFactorExpanded
                            ? Icons.expand_less
                            : Icons.expand_more),
                        onTap: _toggleTwoFactor,
                      ),
                      if (_twoFactorExpanded) _twoFactorSection(),
                      const Divider(height: 1),
                      const ListTile(
                        leading: Icon(Icons.smartphone, color: Colors.teal),
                        title: Text('Version'),
                        subtitle: Text('Version 0.1.0'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading:
                            const Icon(Icons.delete, color: Colors.red),
                        title: const Text(
                          'Delete wallet',
                          style: TextStyle(color: Colors.red),
                        ),
                        subtitle: const Text(
                          'Removes the wallet from this phone. Your 12 '
                          'words can restore it.',
                        ),
                        onTap: _confirmDeleteWallet,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ---- Legal ----
                const Text(
                  'Legal',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.description,
                            color: Colors.teal),
                        title: const Text('Terms & Conditions'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(context, const TermsScreen()),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.privacy_tip,
                            color: Colors.teal),
                        title: const Text('Privacy Policy'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _open(context, const PrivacyPolicyScreen()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
