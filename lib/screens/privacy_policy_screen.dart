// Privacy Policy — VybeD Wallet.
//
// Plain-English policy. What stays on the phone, what leaves it, and why.

import 'package:flutter/material.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const List<(String, String)> _sections = [
    (
      '1. No account, no email',
      'This app has no account system. It never asks for your Gmail, phone '
          'number, or any other personal proof. Your wallet is your 12-word '
          'seed phrase only.',
    ),
    (
      '2. What stays on your phone',
      'Your seed phrase and private key are stored encrypted in your '
          'phone\'s secure storage (Android Keystore / iOS Keychain) and are '
          'used only to sign your transactions on this phone. Your display '
          'name and display picture from the Me page are stored on this '
          'phone only — they are never uploaded anywhere.',
    ),
    (
      '3. What leaves your phone',
      'To show your balance and history, the app sends your wallet address '
          'to the public blockchain explorers it uses (TronGrid for Tron, '
          'Etherscan for Ethereum, BscScan for BNB Chain). They need the '
          'address to look up your money. They may log the request, as any '
          'public service does.',
    ),
    (
      '4. Seed backup (only if you agreed)',
      'If you agreed to a seed backup when you created the wallet, your '
          'seed is saved encrypted on the server, permanently. Only the '
          'owner can view it — other users cannot. You can ask for the '
          'backup to be deleted. If you skipped the backup, no seed is '
          'saved anywhere.',
    ),
    (
      '5. Buying USDT',
      'Buying USDT is handled by Transak. When you buy, Transak collects '
          'your payment details and identity checks (KYC) in their own '
          'widget — that information goes to Transak, not to this app, and '
          'Transak\'s own privacy policy applies to it.',
    ),
    (
      '6. No tracking, no ads',
      'The app has no analytics, no tracking, and no ads. It does not '
          'collect your location, contacts, or anything else from your phone.',
    ),
    (
      '7. Changes',
      'If this policy changes, the new version will appear here in the app.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Policy')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'VybeD Wallet — Privacy Policy',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Version 0.1.0',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 16),
          for (final (title, body) in _sections) ...[
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(body, style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
