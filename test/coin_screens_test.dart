// Coin screens widget tests — detail (amount + $ value), list
// (search + held first), Receive network text, EVM address checksum.
// Run with: flutter test
// No real network — MockClient (CoinGecko) + mock SharedPreferences.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usdt_wallet_app/config.dart';
import 'package:usdt_wallet_app/screens/coin_detail_screen.dart';
import 'package:usdt_wallet_app/screens/coin_list_screen.dart';
import 'package:usdt_wallet_app/screens/evm_send_screen.dart';
import 'package:usdt_wallet_app/screens/receive_screen.dart';
import 'package:usdt_wallet_app/services/coingecko_service.dart';
import 'package:usdt_wallet_app/services/token_list.dart';

const _listJson = '''
[
  {"id":"tether","symbol":"usdt","name":"Tether"},
  {"id":"usd-coin","symbol":"usdc","name":"USD Coin"},
  {"id":"bitcoin","symbol":"btc","name":"Bitcoin"},
  {"id":"binancecoin","symbol":"bnb","name":"BNB"},
  {"id":"litecoin","symbol":"ltc","name":"Litecoin"}
]
''';

const _marketsJson = '''
[
  {"id":"bitcoin","symbol":"btc","name":"Bitcoin","image":"","current_price":90000.5,"market_cap_rank":1,"price_change_percentage_24h":2.5},
  {"id":"tether","symbol":"usdt","name":"Tether","image":"","current_price":1.0,"market_cap_rank":3,"price_change_percentage_24h":0.01}
]
''';

MockClient _mockCoinGecko() {
  return MockClient((request) async {
    if (request.url.path.contains('/coins/list')) {
      return http.Response(_listJson, 200);
    }
    if (request.url.path.contains('/coins/markets')) {
      // ids param ho to sirf wahi coin wapas do (fetchCoinMarket jaisa).
      final ids = request.url.queryParameters['ids'];
      if (ids != null && ids.isNotEmpty) {
        final wanted = ids.split(',');
        final all = CoinGeckoService.parseMarkets(_marketsJson);
        final filtered =
            all.where((m) => wanted.contains(m.id)).toList();
        final body = filtered
            .map((m) => '{"id":"${m.id}","symbol":"${m.symbol}","name":"${m.name}","image":"","current_price":${m.currentPrice},"market_cap_rank":${m.marketCapRank ?? 0},"price_change_percentage_24h":${m.priceChangePercentage24h ?? 0}}')
            .join(',');
        return http.Response('[$body]', 200);
      }
      return http.Response(_marketsJson, 200);
    }
    if (request.url.path.contains('/search')) {
      return http.Response('{"coins":[]}', 200);
    }
    return http.Response('not found', 404);
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CoinDetailScreen — amount + dollar value (dusre wallets jaisa)',
      () {
    testWidgets('held USDT shows amount AND dollar value', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CoinDetailScreen(
            coin: const CoinGeckoCoin(
                id: 'tether', symbol: 'usdt', name: 'Tether'),
            heldBalance: 10,
            usdPrice: 1.0,
            tronAddress: 'TTestAddress12345678901234567890',
            evmAddress: '0x0000000000000000000000000000000000000001',
            currentChainId: 'tron',
            api: CoinGeckoService(client: _mockCoinGecko()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your balance'), findsOneWidget);
      // Amount balance card + Tron network row — dono jagah dikhta hai.
      expect(find.text('10.0000 USDT'), findsWidgets);
      expect(find.text('\$10.00'), findsOneWidget);
      // Tron network row par Receive + Send dono.
      expect(find.text('Receive'), findsWidgets);
      expect(find.text('Send'), findsWidgets);
    });

    testWidgets('Bitcoin shows only price — no Receive/Send', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CoinDetailScreen(
            coin: const CoinGeckoCoin(
                id: 'bitcoin', symbol: 'btc', name: 'Bitcoin'),
            heldBalance: 0,
            tronAddress: 'TTestAddress12345678901234567890',
            evmAddress: '0x0000000000000000000000000000000000000001',
            currentChainId: 'tron',
            api: CoinGeckoService(client: _mockCoinGecko()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("You don't hold this coin yet."), findsOneWidget);
      expect(find.text('\$0.00'), findsOneWidget);
      expect(find.text('Receive'), findsNothing);
      expect(find.text('Send'), findsNothing);
      expect(find.textContaining('only the rate is shown'), findsOneWidget);
    });
  });

  group('CoinListScreen — search + held first', () {
    testWidgets('held coin comes first, search filters locally',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CoinListScreen(
            heldBalancesById: {'tether': 5.0},
            heldBalancesBySymbol: {},
            tronAddress: 'TTestAddress12345678901234567890',
            evmAddress: '0x0000000000000000000000000000000000000001',
            currentChainId: 'tron',
            currentChainLabel: 'Tron',
            api: CoinGeckoService(client: _mockCoinGecko()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tether'), findsOneWidget);
      expect(find.text('Bitcoin'), findsOneWidget);
      expect(find.text('5.0000'), findsOneWidget);
      // Search 'lite' — 500ms debounce ke baad sirf Litecoin.
      await tester.enterText(find.byType(TextField), 'lite');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.text('Litecoin'), findsOneWidget);
      expect(find.text('Bitcoin'), findsNothing);
      expect(find.text('Tether'), findsNothing);
    });
  });

  group('ReceiveScreen — network-aware text', () {
    testWidgets('Ethereum shows ERC20 warning, not TRC20', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReceiveScreen(
            address: '0x0000000000000000000000000000000000000001',
            network: ReceiveNetwork.ethereum,
          ),
        ),
      );
      expect(find.text('Receive on Ethereum'), findsOneWidget);
      expect(find.textContaining('ERC20'), findsOneWidget);
      expect(find.textContaining('TRC20'), findsNothing);
    });

    testWidgets('Tron shows TRC20 warning', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReceiveScreen(
            address: 'TTestAddress12345678901234567890',
            network: ReceiveNetwork.tron,
          ),
        ),
      );
      expect(find.text('Receive USDT'), findsOneWidget);
      expect(find.textContaining('USDT (TRC20)'), findsOneWidget);
    });
  });

  group('EvmSendScreen — EIP-55 checksum live check', () {
    testWidgets('short address shows the length error', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: EvmSendScreen(
            chain: EthereumConfig.chain,
            fromAddress: '0x0000000000000000000000000000000000000001',
            nativeBalance: 1.0,
            tokenBalances: const {},
            tokens: curatedTokens
                .where((t) =>
                    t.id == 'ETH' ||
                    t.id == 'USDT-ERC20' ||
                    t.id == 'SHIB')
                .toList(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '0x123');
      await tester.pump();
      expect(find.textContaining('42 characters long'), findsOneWidget);
    });

    testWidgets('lowercase address shows the no-checksum warning',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: EvmSendScreen(
            chain: EthereumConfig.chain,
            fromAddress: '0x0000000000000000000000000000000000000001',
            nativeBalance: 1.0,
            tokenBalances: const {},
            tokens: curatedTokens
                .where((t) =>
                    t.id == 'ETH' ||
                    t.id == 'USDT-ERC20' ||
                    t.id == 'SHIB')
                .toList(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first,
          '0x5aaeb6053f3e94c9b9a09f33669435e7ef1beaed');
      await tester.pump();
      expect(find.textContaining('no checksum'), findsOneWidget);
    });
  });
}
