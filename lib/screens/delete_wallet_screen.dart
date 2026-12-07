// Delete wallet page — Delete button tap par khulta hai (pura page).
//
//   - Seed phrase YAHIN dikhti hai taaki user delete karne se pehle
//     apne 12 words dekh/save kar le (Vinay final, 2026-12-07).
//   - Neeche red "Delete wallet" button — tap par aakhri confirm,
//     phir pop(true) = delete karo. Cancel/back = kuch nahi hota.
//   - Ye page Me screen ke "Delete wallet" aur My Wallets ke per-wallet
//     Delete — dono se khulta hai. Seed caller load karke deta hai
//     (active wallet ki ya us wallet ki jo delete ho raha hai).
//   - Ye "pura page" delete flow ke liye hai — Me ke seed save section
//     wala "pura page mat kholo" rule is par nahi lagta, wo alag tha.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DeleteWalletScreen extends StatelessWidget {
  final String walletName;
  final String mnemonic;

  const DeleteWalletScreen({
    super.key,
    required this.walletName,
    required this.mnemonic,
  });

  List<String> get _words => mnemonic.split(' ');

  Future<bool> _confirmDelete(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete forever?'),
        content: const Text(
          'This wallet will be removed from this phone. Without the '
          '12 words, it can never be recovered.',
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
    return yes == true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Delete $walletName?')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'This wallet will be deleted from this phone. Your money '
              'stays on the blockchain — you can restore it with your '
              '12 words. Without the 12 words, your money will be lost '
              'forever.',
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 20),
            const Text(
              'Save your seed phrase first:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 4),
            const Text(
              'Never share these 12 words with anyone. Anyone with these '
              'words can take your money.',
              style: TextStyle(fontSize: 13, color: Colors.red),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _words.length; i++)
                  Chip(
                    label: Text('${i + 1}. ${_words[i]}'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: mnemonic));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Seed phrase copied')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
            ),
            const SizedBox(height: 24),
            const Text(
              'Check your 12 seeds before deleting.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            // Delete button waise hi — jaise dialog me tha (red "Delete").
            TextButton(
              onPressed: () async {
                if (await _confirmDelete(context)) {
                  if (context.mounted) Navigator.of(context).pop(true);
                }
              },
              child: const Text(
                'Delete',
                style: TextStyle(color: Colors.red, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
