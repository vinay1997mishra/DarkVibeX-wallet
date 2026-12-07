// Tests: Airdrop/new tokens ka dollar price (CoinGecko token_price).
// Koi network call nahi — sirf pure parsing, isliye ye tests bina
// internet ke chalte hain.

import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/services/coingecko_service.dart';

void main() {
  group('Token prices by contract (airdrop USD value)', () {
    test('contract -> USD price map banta hai (lowercase key)', () {
      final prices = CoinGeckoService.parseTokenPrices(
        '{"0xDAC17F958D2EE523A2206206994597C13D831EC7": {"usd": 1.0}, '
        '"0x55d398326f99059ff775485246999027b3197955": {"usd": 0.999}}',
      );
      expect(
        prices['0xdac17f958d2ee523a2206206994597c13d831ec7'],
        closeTo(1.0, 0.000001),
      );
      expect(
        prices['0x55d398326f99059ff775485246999027b3197955'],
        closeTo(0.999, 0.000001),
      );
    });

    test('USD price na ho to token map me nahi aata (fake 0 nahi)', () {
      final prices = CoinGeckoService.parseTokenPrices(
        '{"0xabc0000000000000000000000000000000000000": {}, '
        '"0xdef0000000000000000000000000000000000000": {"usd": 2.5}}',
      );
      expect(prices.containsKey('0xabc0000000000000000000000000000000000000'),
          isFalse);
      expect(prices['0xdef0000000000000000000000000000000000000'],
          closeTo(2.5, 0.000001));
    });

    test('khaali response -> khaali map', () {
      expect(CoinGeckoService.parseTokenPrices('{}'), isEmpty);
    });

    test('airdrop value: balance x price', () {
      final prices = CoinGeckoService.parseTokenPrices(
        '{"0xabc0000000000000000000000000000000000000": {"usd": 0.5}}',
      );
      const balance = 100.0;
      final usdValue =
          (prices['0xabc0000000000000000000000000000000000000'] ?? 0) *
              balance;
      expect(usdValue, closeTo(50.0, 0.000001));
    });
  });
}
