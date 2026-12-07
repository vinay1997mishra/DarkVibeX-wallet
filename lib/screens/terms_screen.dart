// Terms & Conditions — VybeD Wallet.
//
// Plain-English, honest terms for a non-custodial wallet. The seed-backup
// wording is reused verbatim from SeedBackupPolicy (single source) —
// never paraphrase it here.

import 'package:flutter/material.dart';

import '../services/seed_backup_service.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  static const List<(String, String)> _sections = [
    (
      '1. What this app is',
      'VybeD Wallet is a non-custodial crypto wallet. It holds no '
          'account for you and no money of yours: your money lives on the '
          'blockchain, and only your 12 words can open it. There is no '
          'login with Gmail or any other proof.',
    ),
    (
      '2. Your 12 words are your wallet',
      'The wallet is created from your 12-word seed phrase only. Those '
          'words are the ONLY way back into your wallet. If you lose them, '
          'your funds cannot be recovered by anyone — not by the app, not '
          'by the owner, not by support. Never share your 12 words with '
          'anyone, including anyone who claims to be support.',
    ),
    (
      '3. Seed backup (only if you agreed)',
      'When you created the wallet, you chose whether your seed backup is '
          'saved. The rules of that choice are:',
    ),
    (
      '4. Fees',
      'Swap fee: 0.09% of the swapped amount, charged in the coin you '
          'receive. Monthly wallet fee: \$0.01 flat per month, due on the '
          'last day of the month. The app shows the monthly fee and its due '
          'date, but it does NOT deduct it from your balance itself — '
          'without a server that deduction is not possible yet, so no fee '
          'is ever taken silently and no fake "fee paid" is shown.',
    ),
    (
      '5. Buying USDT',
      'Buying USDT is handled by Transak, inside their own widget. Payment '
          'and identity checks (KYC) happen with Transak, not in this app. '
          'The rate shown in the app is a LIVE online market estimate '
          '(CoinGecko) — there is no fixed rate anywhere in Buy. Transak '
          'shows its own live buy rate and fees on the checkout screen, '
          'and that checkout rate is final.',
    ),
    (
      '6. Sending money',
      'Always check the address and the network before you send. A '
          'transfer sent to the wrong address cannot be reversed, and no '
          'refund will be given. The app starts on the Nile testnet so you '
          'can learn with free test money before you use real money.',
    ),
    (
      '7. Your responsibility',
      'You are responsible for your 12 words, for keeping your phone safe, '
          'and for every transaction you confirm. Crypto prices move fast '
          'and the app makes no promise about the value of any coin.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Terms & Conditions')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'VybeD Wallet — Terms & Conditions',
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
            // Seed-backup rules, verbatim from the single source.
            if (title.startsWith('3.')) ...[
              ...SeedBackupPolicy.ruleLines.map(
                (line) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '\u2022 $line',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '"${SeedBackupPolicy.exactNotice}"',
                  style: const TextStyle(
                    fontSize: 14,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ],
        ],
      ),
    );
  }
}
