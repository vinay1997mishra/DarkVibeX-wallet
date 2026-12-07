// CoinGecko — poori coin list + search + live price (FREE API, no key).
//
// Mr. Wrong (2026-12-07): search karne par SAARE coins show hone chahiye
// (USDT, USDC, Bitcoin, Binance, Litecoin — jitne bhi coins hain).
// Source: CoinGecko free API, bina key ke (2026-12-07 ko live verify hua):
//   - GET /coins/list → 21,010 coins EK call me (id, symbol, name).
//   - GET /search?query=... → naam/symbol se matching coins (rank + icon).
//   - GET /coins/markets?vs_currency=usd&per_page=250&page=N → live price
//     + market-cap rank (pagination: per_page max 250).
//
// RATE LIMIT (bina key ke ~3–15 calls/min + 429 milta hai), isliye:
//   - /coins/list EK BAAR fetch karke phone par cache hoti hai (24h) —
//     search us cached list par LOCAL filter hota hai, har keystroke par
//     network call NAHI hoti.
//   - Search field par 500ms debounce (UI side).
//   - Price sirf top coins (markets page 1 = rank 1–250) aur detail screen
//     par single-coin call se aata hai.
//
// HONEST LIMIT: CoinGecko list me fake/scam token bhi ho sakte hain —
// detail screen par contract verify karne ka note dikhta hai.

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// /coins/list ka ek coin — sirf pehchan (price nahi hoti isme).
class CoinGeckoCoin {
  final String id; // 'tether', 'usd-coin', 'bitcoin' ...
  final String symbol; // 'usdt', 'usdc', 'btc' ...
  final String name; // 'Tether', 'USD Coin', 'Bitcoin' ...

  const CoinGeckoCoin({
    required this.id,
    required this.symbol,
    required this.name,
  });

  factory CoinGeckoCoin.fromJson(Map<String, dynamic> json) {
    return CoinGeckoCoin(
      id: json['id']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'symbol': symbol, 'name': name};
}

/// /search ka ek result — rank + icon ke saath.
class CoinGeckoSearchResult {
  final String id;
  final String symbol;
  final String name;
  final int? marketCapRank;
  final String thumb; // chhota icon URL (khaali ho sakta hai)

  const CoinGeckoSearchResult({
    required this.id,
    required this.symbol,
    required this.name,
    this.marketCapRank,
    this.thumb = '',
  });

  factory CoinGeckoSearchResult.fromJson(Map<String, dynamic> json) {
    return CoinGeckoSearchResult(
      id: json['id']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      marketCapRank: (json['market_cap_rank'] as num?)?.toInt(),
      thumb: json['thumb']?.toString() ?? '',
    );
  }
}

/// /coins/markets ka ek coin — live price + rank + 24h change.
class CoinGeckoMarket {
  final String id;
  final String symbol;
  final String name;
  final String image;
  final double currentPrice;
  final int? marketCapRank;
  final double? priceChangePercentage24h;

  const CoinGeckoMarket({
    required this.id,
    required this.symbol,
    required this.name,
    required this.image,
    required this.currentPrice,
    this.marketCapRank,
    this.priceChangePercentage24h,
  });

  factory CoinGeckoMarket.fromJson(Map<String, dynamic> json) {
    return CoinGeckoMarket(
      id: json['id']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      image: json['image']?.toString() ?? '',
      currentPrice: (json['current_price'] as num?)?.toDouble() ?? 0,
      marketCapRank: (json['market_cap_rank'] as num?)?.toInt(),
      priceChangePercentage24h:
          (json['price_change_percentage_24h'] as num?)?.toDouble(),
    );
  }
}

/// List screen ki ek row — CoinGecko coin + wallet balance (agar held ho).
class CoinListEntry {
  final CoinGeckoCoin coin;
  final double? balance; // null = held nahi (UI me '—')
  final double? usdPrice; // null = price nahi pata

  const CoinListEntry({required this.coin, this.balance, this.usdPrice});

  bool get isHeld => balance != null && balance! > 0;

  /// Held amount ki dollar value (balance × price) — dono hon to hi.
  double? get usdValue =>
      balance != null && usdPrice != null ? balance! * usdPrice! : null;
}

class CoinGeckoService {
  CoinGeckoService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _base = 'https://api.coingecko.com/api/v3';

  static const _listCacheKey = 'coingecko_coins_json';
  static const _listCacheAtKey = 'coingecko_coins_updated_at';

  /// Cached list kitne time tak fresh rehti hai (phir dobara fetch).
  static const cacheMaxAge = Duration(hours: 24);

  // ---------------------------------------------------------------------------
  // Pure parsers — bina network ke test hote hain
  // ---------------------------------------------------------------------------

  static List<CoinGeckoCoin> parseCoinList(String body) {
    final json = jsonDecode(body) as List;
    return json
        .whereType<Map<String, dynamic>>()
        .map(CoinGeckoCoin.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  static List<CoinGeckoSearchResult> parseSearchResults(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final coins = json['coins'];
    if (coins is! List) return [];
    return coins
        .whereType<Map<String, dynamic>>()
        .map(CoinGeckoSearchResult.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  static List<CoinGeckoMarket> parseMarkets(String body) {
    final json = jsonDecode(body) as List;
    return json
        .whereType<Map<String, dynamic>>()
        .map(CoinGeckoMarket.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  /// Airdrop/new tokens ka dollar price (contract se) — pure parser.
  /// Returns: lowercase contract address -> USD price (sirf mile hue —
  /// price na mile to token map me nahi aata, kabhi fake \$0 nahi).
  static Map<String, double> parseTokenPrices(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final out = <String, double>{};
    for (final entry in json.entries) {
      final data = entry.value;
      if (data is Map) {
        final usd = data['usd'];
        if (usd is num) out[entry.key.toLowerCase()] = usd.toDouble();
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Network calls
  // ---------------------------------------------------------------------------

  /// Poori coin list — pehle cache (24h), nahi to ek network call.
  /// [forceRefresh] = true ho to cache ignore karke dobara fetch karo.
  Future<List<CoinGeckoCoin>> fetchCoinList({bool forceRefresh = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!forceRefresh) {
      final cached = prefs.getString(_listCacheKey);
      final updatedAt = prefs.getInt(_listCacheAtKey) ?? 0;
      final ageMs =
          DateTime.now().millisecondsSinceEpoch - updatedAt;
      if (cached != null &&
          cached.isNotEmpty &&
          ageMs < cacheMaxAge.inMilliseconds) {
        try {
          return parseCoinList(cached);
        } catch (_) {
          // Cache toota ho to neeche se dobara fetch karo.
        }
      }
    }
    final res = await _client.get(Uri.parse('$_base/coins/list'));
    if (res.statusCode != 200) {
      throw Exception(
        'Coin list could not be loaded (CoinGecko HTTP ${res.statusCode}).',
      );
    }
    final coins = parseCoinList(res.body);
    await prefs.setString(_listCacheKey, res.body);
    await prefs.setInt(
      _listCacheAtKey,
      DateTime.now().millisecondsSinceEpoch,
    );
    return coins;
  }

  /// CoinGecko /search — query khaali ho to khaali list (local filter
  /// use karo). Rate limit se bachne ke liye UI 500ms debounce karta hai.
  Future<List<CoinGeckoSearchResult>> searchCoins(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final uri =
        Uri.parse('$_base/search').replace(queryParameters: {'query': q});
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw Exception('Search failed (CoinGecko HTTP ${res.statusCode}).');
    }
    return parseSearchResults(res.body);
  }

  /// Live price + rank — page 1 = rank 1–250, page 2 = 251–500.
  /// [ids] do to sirf un coins ki markets aati hain (detail screen).
  Future<List<CoinGeckoMarket>> fetchMarkets({
    int page = 1,
    int perPage = 250,
    List<String>? ids,
  }) async {
    final params = <String, String>{
      'vs_currency': 'usd',
      'order': 'market_cap_desc',
      'per_page': '$perPage',
      'page': '$page',
      'sparkline': 'false',
    };
    if (ids != null && ids.isNotEmpty) params['ids'] = ids.join(',');
    final uri = Uri.parse('$_base/coins/markets')
        .replace(queryParameters: params);
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw Exception(
        'Prices could not be loaded (CoinGecko HTTP ${res.statusCode}).',
      );
    }
    return parseMarkets(res.body);
  }

  /// Ek coin ki live market (detail screen) — na mile to null.
  Future<CoinGeckoMarket?> fetchCoinMarket(String id) async {
    final markets = await fetchMarkets(page: 1, perPage: 1, ids: [id]);
    return markets.isEmpty ? null : markets.first;
  }

  /// Airdrop/new tokens ka dollar price — contract address se.
  /// [platform]: 'tron' / 'ethereum' / 'binance-smart-chain'.
  /// Price na mile to khaali map (caller sirf balance dikhata hai).
  Future<Map<String, double>> fetchTokenPricesByContract({
    required String platform,
    required List<String> contractAddresses,
  }) async {
    final addresses =
        contractAddresses.where((c) => c.isNotEmpty).toSet().toList();
    if (addresses.isEmpty) return {};
    final uri =
        Uri.parse('$_base/simple/token_price/$platform').replace(
      queryParameters: {
        'contract_addresses': addresses.join(','),
        'vs_currencies': 'usd',
      },
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw Exception(
        'Token prices could not be loaded (CoinGecko HTTP ${res.statusCode}).',
      );
    }
    return parseTokenPrices(res.body);
  }

  // ---------------------------------------------------------------------------
  // List merge + filter — pure, bina network ke test hote hain
  // ---------------------------------------------------------------------------

  /// Cached coin list + wallet balances se list entries banao.
  /// Held coins (balance > 0) pehle, baaki usi order me. Balance match:
  /// pehle CoinGecko id se, nahi to symbol (uppercase) se.
  static List<CoinListEntry> buildEntries({
    required List<CoinGeckoCoin> coins,
    required Map<String, double> balancesById,
    required Map<String, double> balancesBySymbol,
    Map<String, double>? pricesById,
  }) {
    final entries = coins.map((coin) {
      final balance = balancesById[coin.id] ??
          balancesBySymbol[coin.symbol.toUpperCase()];
      return CoinListEntry(
        coin: coin,
        balance: balance,
        usdPrice: pricesById?[coin.id],
      );
    }).toList();
    entries.sort((a, b) {
      if (a.isHeld && !b.isHeld) return -1;
      if (!a.isHeld && b.isHeld) return 1;
      return 0; // baaki ka order waisa hi (stable sort)
    });
    return entries;
  }

  /// Local filter — naam ya symbol me query ho (case-insensitive).
  /// Zyada results ho to pehle [limit] dikhao.
  static List<CoinListEntry> filterEntries(
    List<CoinListEntry> entries,
    String query, {
    int limit = 200,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return entries;
    final filtered = entries.where((e) {
      return e.coin.name.toLowerCase().contains(q) ||
          e.coin.symbol.toLowerCase().contains(q);
    }).toList();
    return filtered.length > limit ? filtered.sublist(0, limit) : filtered;
  }
}
