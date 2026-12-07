// All coins — search + puri list + har coin ka balance.
//
// Mr. Wrong (2026-12-07): search karne par SAARE coins show hone chahiye
// (USDT, USDC, Bitcoin, Binance, Litecoin — jitne bhi coins hain), puri
// list dikhegi aur har coin me kitna balance hai wo dikhega.
//
//   - List: CoinGecko /coins/list (21,010 coins, phone par cached, 24h).
//     Search us cached list par LOCAL filter hai (har keystroke par
//     network call nahi) — 500ms debounce.
//   - Price: CoinGecko /coins/markets page 1 (rank 1–250) — list rows aur
//     detail me dollar value ke liye.
//   - Balance: Home se aata hai (current network ka) — held coins upar,
//     baaki par '—'. Bitcoin/Litecoin/Solana jaise chains ka balance is
//     wallet me kabhi nahi dikh sakta (sirf Tron/Ethereum/BSC supported
//     hain) — unka sirf price dikhta hai.
//   - Tap par CoinDetailScreen khulta hai (amount + dollar value).

import 'dart:async';

import 'package:flutter/material.dart';

import '../services/coingecko_service.dart';
import 'coin_detail_screen.dart';

class CoinListScreen extends StatefulWidget {
  /// Current network ke held balances — CoinGecko id se (jaise 'tether').
  final Map<String, double> heldBalancesById;

  /// Symbol se balance (detected/custom tokens jinka CoinGecko id nahi).
  final Map<String, double> heldBalancesBySymbol;

  final String tronAddress;
  final String evmAddress;
  final String currentChainId; // 'tron' | 'ethereum' | 'bsc'
  final String currentChainLabel; // 'Tron' | 'Ethereum' | 'BNB Smart Chain'

  /// Test override — production code leaves it null (real service).
  final CoinGeckoService? api;

  const CoinListScreen({
    super.key,
    required this.heldBalancesById,
    required this.heldBalancesBySymbol,
    required this.tronAddress,
    required this.evmAddress,
    required this.currentChainId,
    required this.currentChainLabel,
    this.api,
  });

  @override
  State<CoinListScreen> createState() => _CoinListScreenState();
}

class _CoinListScreenState extends State<CoinListScreen> {
  late final CoinGeckoService _api;
  final _searchController = TextEditingController();

  List<CoinListEntry> _entries = [];
  Map<String, double> _pricesById = {};
  Map<String, String> _imagesById = {};
  Map<String, int> _ranksById = {};
  bool _loading = true;
  String? _error;
  String _query = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? CoinGeckoService();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // List + top-250 prices ek saath (list cache se aati hai aksar).
      final results = await Future.wait([
        _api.fetchCoinList(forceRefresh: forceRefresh),
        _api.fetchMarkets(page: 1, perPage: 250),
      ]);
      final coins = results[0] as List<CoinGeckoCoin>;
      final markets = results[1] as List<CoinGeckoMarket>;
      if (!mounted) return;
      setState(() {
        _pricesById = {for (final m in markets) m.id: m.currentPrice};
        _imagesById = {
          for (final m in markets)
            if (m.image.isNotEmpty) m.id: m.image
        };
        _ranksById = {
          for (final m in markets)
            if (m.marketCapRank != null) m.id: m.marketCapRank!
        };
        _entries = CoinGeckoService.buildEntries(
          coins: coins,
          balancesById: widget.heldBalancesById,
          balancesBySymbol: widget.heldBalancesBySymbol,
          pricesById: _pricesById,
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    // 500ms debounce — har keystroke par list rebuild nahi hoti.
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _query = value);
    });
  }

  Future<void> _openDetail(CoinListEntry entry) async {
    final result = await Navigator.of(context).push<CoinSendRequest>(
      MaterialPageRoute(
        builder: (_) => CoinDetailScreen(
          coin: entry.coin,
          heldBalance: entry.balance ?? 0,
          usdPrice: entry.usdPrice,
          tronAddress: widget.tronAddress,
          evmAddress: widget.evmAddress,
          currentChainId: widget.currentChainId,
        ),
      ),
    );
    // Detail se Send chuna ho to request Home tak pahunchao.
    if (result != null && mounted) {
      Navigator.of(context).pop<CoinSendRequest>(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = CoinGeckoService.filterEntries(_entries, _query);
    final totalMatches = _query.isEmpty
        ? _entries.length
        : _entries
            .where((e) =>
                e.coin.name.toLowerCase().contains(_query.toLowerCase()) ||
                e.coin.symbol.toLowerCase().contains(_query.toLowerCase()))
            .length;

    return Scaffold(
      appBar: AppBar(title: const Text('All Coins')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: 'Search coins (USDT, Bitcoin, Litecoin...)',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: _onSearchChanged,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _loading
                        ? 'Loading coins...'
                        : '${visible.length} of $totalMatches coins'
                            '${totalMatches > visible.length ? ' (first ${visible.length} shown)' : ''}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              'Balances are shown for the current network '
              '(${widget.currentChainLabel}). Coins on other chains '
              '(Bitcoin, Litecoin, Solana...) show only their price here — '
              'this wallet supports Tron, Ethereum and BNB Smart Chain.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(_error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.red)),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () => _load(forceRefresh: true),
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(forceRefresh: true),
                        child: ListView.builder(
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final entry = visible[index];
                            final coin = entry.coin;
                            final image = _imagesById[coin.id];
                            final rank = _ranksById[coin.id];
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 2),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundImage: image != null
                                      ? NetworkImage(image)
                                      : null,
                                  child: image == null
                                      ? Text(
                                          coin.symbol.isNotEmpty
                                              ? coin.symbol[0]
                                                  .toUpperCase()
                                              : '?',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold),
                                        )
                                      : null,
                                ),
                                title: Text(
                                  coin.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  '${coin.symbol.toUpperCase()}'
                                  '${rank != null ? ' • #$rank' : ''}',
                                ),
                                trailing: entry.isHeld
                                    ? Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            entry.balance!
                                                .toStringAsFixed(4),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold),
                                          ),
                                          if (entry.usdValue != null)
                                            Text(
                                              '\$${entry.usdValue!.toStringAsFixed(2)}',
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.grey),
                                            ),
                                        ],
                                      )
                                    : const Text('—',
                                        style: TextStyle(color: Colors.grey)),
                                onTap: () => _openDetail(entry),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
