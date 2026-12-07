// Buy USDT — COMING SOON (Mr. Wrong, 2026-12-07).
//
// Buy button Home par visible rehta hai, tap karne par ye screen
// khulti hai — lekin actual Buy (Transak on-ramp) NAHI chalta.
// Transak flow yahan se disconnect hai: na quote, na widget URL,
// na browser launch. Jab Buy aayega, tab ye screen dobara banegi.
//
// Dormant code (kabhi call nahi hota): lib/services/buy_service.dart
// (Transak widget URL + launch) aur lib/services/buy_link.dart
// (shareable buy link parse) — deep link parse sirf ye pehchanne ke
// liye hai ki link Buy ka tha, phir bhi Coming Soon hi khulta hai.

import 'package:flutter/material.dart';

import '../services/buy_link.dart';
import '../services/buy_service.dart';

class BuyScreen extends StatelessWidget {
  /// Kept for call-site compatibility (Home + deep link) — Coming Soon
  /// screen ko inki zaroorat nahi hai, values ignore hoti hain.
  const BuyScreen({
    super.key,
    String tronAddress = '',
    String evmAddress = '',
    BuyLinkParams? initialParams,
    BuyService? buyService,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buy USDT')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.shopping_cart_outlined,
                  size: 72, color: Colors.teal),
              SizedBox(height: 24),
              Text(
                'Coming Soon',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 12),
              Text(
                'Buying USDT with fiat (UPI, Card, Bank Transfer) is '
                'coming soon.\n\nYou can already receive and send crypto '
                'in this wallet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.grey),
              ),
              SizedBox(height: 16),
              Text(
                'No payment is taken here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
