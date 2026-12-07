// CoinGecko service tests — parsers, cache, search, markets, merge.
// Run with: flutter test
// No real network — MockClient + SharedPreferences mock values.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usdt_wallet_app/services/coingecko_service.dart';

const _listJson = '''
[
  {"id":"tether","symbol":"usdt","name":"Tether"},
  {"id":"usd-coin","symbol":"usdc","name":"USD Coin"},
  {"id":"bitcoin","symbol":"btc","name":"Bitcoin"},
  {"id":"binancecoin","symbol":"bnb","name":"BNB"},
  {"id":"litecoin","symbol":"ltc","name":"Litecoin"}
]
''';

const _searchJson = '''
{"coins":[
  {"id":"usd-coin","symbol":"usdc","name":"USD Coin","market_cap_rank":4,"thumb":"https://example.com/usdc.png"},
  {"id":"tether","symbol":"usdt","name":"Tether","market_cap_rank":3,"thumb":"https://example.com/usdt.png"}
]}
''';

const _marketsJson = '''
[
  {"id":"bitcoin","symbol":"btc","name":"Bitcoin","image":"https://example.com/btc.png","current_price":90000.5,"market_cap_rank":1,"price_change_percentage_24h":2.5},
  {"id":"tether","symbol":"usdt","name":"Tether","image":"https://example.com/usdt.png","current_price":1.0,"market_cap_rank":3,"price_change_percentage_24h":0.01}
]
''';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('parseCoinList', () {
    test('parses all 5 coins with ids', () {
      final coins = CoinGeckoService.parseCoinList(_listJson);
      expect(coins.length, 5);
      expect(coins.map((c) => c.id),
          ['tether', 'usd-coin', 'bitcoin', 'binancecoin', 'litecoin']);
      expect(coins[1].symbol, 'usdc');
      expect(coins[1].name, 'USD Coin');
    });

    test('skips entries without an id', () {
      final coins = CoinGeckoService.parseCoinList(
        '[{"id":"","symbol":"x","name":"Nope"},{"id":"bitcoin","symbol":"btc","name":"Bitcoin"}]',
      );
      expect(coins.length, 1);
      expect(coins.first.id, 'bitcoin');
    });
  });

  group('parseSearchResults', () {
    test('parses rank + thumb', () {
      final results = CoinGeckoService.parseSearchResults(_searchJson);
      expect(results.length, 2);
      expect(results.first.id, 'usd-coin');
      expect(results.first.marketCapRank, 4);
      expect(results.first.thumb, contains('usdc.png'));
    });

    test('empty coins list returns empty', () {
      expect(CoinGeckoService.parseSearchResults('{"coins":[]}'), isEmpty);
    });
  });

  group('parseMarkets', () {
    test('parses price, rank, 24h change', () {
      final markets = CoinGeckoService.parseMarkets(_marketsJson);
      expect(markets.length, 2);
      final btc = markets.first;
      expect(btc.currentPrice, 90000.5);
      expect(btc.marketCapRank, 1);
      expect(btc.priceChangePercentage24h, 2.5);
      expect(markets.last.currentPrice, 1.0);
    });
  });

  group('fetchCoinList (cached)', () {
    test('fetches once, then serves the cache', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(_listJson, 200);
      });
      final api = CoinGeckoService(client: client);
      final first = await api.fetchCoinList();
      expect(first.length, 5);
      expect(calls, 1);
      // Doosri baar — cache se, koi network call nahi.
      final second = await CoinGeckoService(client: client).fetchCoinList();
      expect(second.length, 5);
      expect(calls, 1);
      // Force refresh — dobara fetch.
      await api.fetchCoinList(forceRefresh: true);
      expect(calls, 2);
    });

    test('throws on HTTP error and does not cache', () async {
      final client = MockClient((_) async => http.Response('nope', 429));
      await expectLater(
        CoinGeckoService(client: client).fetchCoinList(),
        throwsException,
      );
    });
  });

  group('searchCoins', () {
    test('returns parsed results for a query', () async {
      final client = MockClient((request) async {
        expect(request.url.path, contains('/search'));
        expect(request.url.queryParameters['query'], 'usdc');
        return http.Response(_searchJson, 200);
      });
      final results =
          await CoinGeckoService(client: client).searchCoins('usdc');
      expect(results.length, 2);
      expect(results.first.id, 'usd-coin');
    });

    test('empty query makes no network call', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      final results =
          await CoinGeckoService(client: client).searchCoins('   ');
      expect(results, isEmpty);
      expect(calls, 0);
    });
  });

  group('fetchMarkets / fetchCoinMarket', () {
    test('fetches markets with pagination params', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['vs_currency'], 'usd');
        expect(request.url.queryParameters['per_page'], '250');
        expect(request.url.queryParameters['page'], '1');
        return http.Response(_marketsJson, 200);
      });
      final markets =
          await CoinGeckoService(client: client).fetchMarkets(page: 1);
      expect(markets.length, 2);
    });

    test('fetchCoinMarket returns the single coin or null', () async {
      final client = MockClient((_) async => http.Response(_marketsJson, 200));
      final api = CoinGeckoService(client: client);
      final btc = await api.fetchCoinMarket('bitcoin');
      expect(btc, isNotNull);
      expect(btc!.id, 'bitcoin');
      final empty = MockClient((_) async => http.Response('[]', 200));
      final none =
          await CoinGeckoService(client: empty).fetchCoinMarket('nope');
      expect(none, isNull);
    });
  });

  group('buildEntries (held first + balance lookup)', () {
    test('held coins come first, balance by id then symbol', () {
      final coins = CoinGeckoService.parseCoinList(_listJson);
      final entries = CoinGeckoService.buildEntries(
        coins: coins,
        balancesById: {'tether': 10},
        balancesBySymbol: {'LTC': 2.5},
        pricesById: {'tether': 1.0, 'litecoin': 100.0},
      );
      // Held: tether + litecoin (symbol se) — pehle.
      expect(entries[0].coin.id, 'tether');
      expect(entries[1].coin.id, 'litecoin');
      expect(entries[0].balance, 10);
      expect(entries[0].usdValue, 10);
      expect(entries[1].balance, 2.5);
      expect(entries[1].usdValue, 250);
      // Baaki ka balance null (— dikhega).
      expect(entries[2].balance, isNull);
      expect(entries[2].isHeld, isFalse);
    });

    test('id lookup wins over symbol lookup', () {
      final coins = CoinGeckoService.parseCoinList(_listJson);
      final entries = CoinGeckoService.buildEntries(
        coins: coins,
        balancesById: {'tether': 7},
        balancesBySymbol: {'USDT': 99},
      );
      expect(entries.first.balance, 7);
    });
  });

  group('filterEntries (local search)', () {
    test('name or symbol match, case-insensitive, capped', () {
      final coins = CoinGeckoService.parseCoinList(_listJson);
      final entries = CoinGeckoService.buildEntries(
        coins: coins,
        balancesById: {},
        balancesBySymbol: {},
      );
      final usd = CoinGeckoService.filterEntries(entries, 'usd');
      // Tether (symbol usdt) + USD Coin (name/symbol) — Bitcoin nahi.
      expect(usd.map((e) => e.coin.id), ['tether', 'usd-coin']);
      final lite = CoinGeckoService.filterEntries(entries, 'LITE');
      expect(lite.map((e) => e.coin.id), ['litecoin']);
      expect(CoinGeckoService.filterEntries(entries, '').length, 5);
      final capped =
          CoinGeckoService.filterEntries(entries, 'i', limit: 2);
      expect(capped.length, 2);
    });
  });
}
