import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Kaunsa network ka address dikh raha hai — warning text usi hisab se.
/// Tron par sirf USDT (TRC20); Ethereum/BSC par us chain ke coins.
enum ReceiveNetwork { tron, ethereum, bsc }

/// Shows your address as a QR code so someone can send you crypto.
/// Warning hamesha current network ke hisab se dikhta hai (pehle har
/// network par TRC20 wala text dikhta tha — galat tha).
class ReceiveScreen extends StatelessWidget {
  final String address;
  final ReceiveNetwork network;

  const ReceiveScreen({
    super.key,
    required this.address,
    this.network = ReceiveNetwork.tron,
  });

  String get _title {
    switch (network) {
      case ReceiveNetwork.tron:
        return 'Receive USDT';
      case ReceiveNetwork.ethereum:
        return 'Receive on Ethereum';
      case ReceiveNetwork.bsc:
        return 'Receive on BNB Smart Chain';
    }
  }

  String get _warning {
    switch (network) {
      case ReceiveNetwork.tron:
        return 'Send only USDT (TRC20) to this address. If you send any '
            'other coin (like Bitcoin or Ethereum USDT), your money will '
            'be lost forever.';
      case ReceiveNetwork.ethereum:
        return 'Send only coins on the Ethereum network (ERC20) to this '
            'address — like ETH or USDT (ERC20). If you send a coin from '
            'another network (like Tron USDT or Bitcoin), your money may '
            'be lost forever.';
      case ReceiveNetwork.bsc:
        return 'Send only coins on the BNB Smart Chain (BEP20) to this '
            'address — like BNB or USDT (BEP20). If you send a coin from '
            'another network (like Tron USDT or Bitcoin), your money may '
            'be lost forever.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: QrImageView(
                  data: address,
                  version: QrVersions.auto,
                  size: 220,
                ),
              ),
            ),
            const SizedBox(height: 20),
            SelectableText(
              address,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: address));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Address copied')),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy address'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _warning,
                style: const TextStyle(color: Colors.orange),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
