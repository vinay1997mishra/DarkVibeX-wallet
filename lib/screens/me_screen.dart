// Me page: profile (name + display picture), settings, legal.
//
// The wallet's home page stays the single place for balances and
// sending money; everything about "me" lives here.

import 'dart:io';

import 'package:flutter/material.dart';

import '../config.dart';
import '../services/monthly_fee_service.dart';
import '../services/profile_service.dart';
import '../services/seed_backup_service.dart';
import '../services/wallet_service.dart';
import '../utils/format.dart';
import 'privacy_policy_screen.dart';
import 'terms_screen.dart';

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

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final name = await _profile.getName();
    final dpPath = await _profile.getDpPath();
    final address = await _loadAddress();
    if (!mounted) return;
    setState(() {
      _name = name;
      _dpPath = dpPath;
      _address = address;
      _loading = false;
    });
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

  Future<void> _confirmDeleteWallet() async {
    final yes = await showDialog<bool>(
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
    if (yes == true) {
      // Logout date record karo — deleteWallet() se PEHLE. Isi din se
      // seed-backup recovery ki 3-month window shuru hoti hai
      // (logout day se 3 months, wallet creation day se nahi).
      await _seedBackup.recordLogout();
      await WalletService().deleteWallet();
      widget.onWalletDeleted();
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
                        leading: const Icon(Icons.info_outline,
                            color: Colors.amber),
                        title: const Text('Monthly fee'),
                        subtitle: Text(
                          '\$0.01 flat \u2022 Next fee: '
                          '${MonthlyFeeService.dueDateLabel()} '
                          '(last day of the month)',
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading:
                            const Icon(Icons.language, color: Colors.teal),
                        title: const Text('Network'),
                        subtitle: Text(TronConfig.networkName),
                      ),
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
