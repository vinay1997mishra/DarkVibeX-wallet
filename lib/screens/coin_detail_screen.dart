// Coin detail — list par tap karne se khulta hai (jaise dusre wallets
// me hota hai: Trust Wallet / MetaMask jaisa).
//
// Dikhata hai:
//   - Live price (USD) + 24h change + market-cap rank (CoinGecko).
//   - YOUR BALANCE: amount (coin) + dollar value (USD me kitne dollar)
//     — dono. Held na ho to 0 dikhega.
//   - Supported networks (Tron / Ethereum / BNB Smart Chain): har network
//     par Receive + Send. Is wallet me sirf ye 3 chains supported hain —
//     Bitcoin, Litecoin, Solana jaise coins ka balance/receive/send
//     NAHI ho sakta (unke liye chain support nahi hai); unka sirf price
//     dikhta hai.
//   - Scam-token warning: CoinGecko list me fake token bhi ho sakte hain.

import 'package:flutter/material.dart';

import '../services/coingecko_service.dart';
import '../services/token_list.dart';
import 'receive_screen.dart';

/// Detail screen se Home ko wapas — is coin ko bhejo.
/// Home chain switch karke sahi send screen kholta hai.
class CoinSendRequest {
  final String chainId; // 'tron' | 'ethereum' | 'bsc'
  final String tokenId; // curated token id, jaise 'USDT-TRC20'

  const CoinSendRequest({required this.chainId, required this.tokenId});
}

class CoinDetailScreen extends StatefulWidget {
  final CoinGeckoCoin coin;
  final double heldBalance; // current network par is coin ka balance
  final double? usdPrice; // markets cache se (na ho to live fetch)
  final String tronAddress;
  final String evmAddress;
  final String currentChainId; // 'tron' | 'ethereum' | 'bsc'

  /// Test override — production code leaves it null (real service).
  final CoinGeckoService? api;

  const CoinDetailScreen({
    super.key,
    required this.coin,
    required this.heldBalance,
    this.usdPrice,
    required this.tronAddress,
    required this.evmAddress,
    required this.currentChainId,
    this.api,
  });

  @override
  State<CoinDetailScreen> createState() => _CoinDetailScreenState();
}

class _CoinDetailScreenState extends State<CoinDetailScreen> {
  late final CoinGeckoService _api;
  CoinGeckoMarket? _market;
  bool _loadingPrice = true;
  String? _priceError;

  double? get _price => _market?.currentPrice ?? widget.usdPrice;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? CoinGeckoService();
    _loadMarket();
  }

  Future<void> _loadMarket() async {
    try {
      final market = await _api.fetchCoinMarket(widget.coin.id);
      if (!mounted) return;
      setState(() {
        _market = market;
        _loadingPrice = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _priceError = e.toString().replaceFirst('Exception: ', '');
        _loadingPrice = false;
      });
    }
  }

  /// Is coin ko is wallet me kaunse networks par support hai (curated
  /// list se). BTC jaise quote-only coins bhi match hote hain — un par
  /// sirf price dikhta hai, Receive/Send nahi.
  List<TokenInfo> get _supportedTokens => curatedTokens
      .where((t) => t.coinGeckoId == widget.coin.id)
      .toList();

  String _chainIdFor(TokenInfo token) {
    if (token.id == 'USDT-TRC20' || token.id == 'TRX') return 'tron';
    if (token.id == 'USDT-ERC20' ||
        token.id == 'ETH' ||
        token.id == 'SHIB') {
      return 'ethereum';
    }
    return 'bsc';
  }

  String _addressFor(TokenInfo token) =>
      _chainIdFor(token) == 'tron' ? widget.tronAddress : widget.evmAddress;

  ReceiveNetwork _receiveNetworkFor(TokenInfo token) {
    switch (_chainIdFor(token)) {
      case 'tron':
        return ReceiveNetwork.tron;
      case 'ethereum':
        return ReceiveNetwork.ethereum;
      default:
        return ReceiveNetwork.bsc;
    }
  }

  /// Is row (network) ka balance — sirf current network ka pata hai.
  double? _balanceFor(TokenInfo token) =>
      _chainIdFor(token) == widget.currentChainId ? widget.heldBalance : null;

  @override
  Widget build(BuildContext context) {
    final coin = widget.coin;
    final market = _market;
    final price = _price;
    final change = market?.priceChangePercentage24h;
    final balance = widget.heldBalance;
    final usdValue =
        price != null && balance > 0 ? balance * price : null;
    final supported = _supportedTokens;

    return Scaffold(
      appBar: AppBar(title: Text(coin.name)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ---- Header: icon + naam + rank ----
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundImage:
                    market != null && market.image.isNotEmpty
                        ? NetworkImage(market.image)
                        : null,
                child: market == null || market.image.isEmpty
                    ? Text(
                        coin.symbol.isNotEmpty
                            ? coin.symbol[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      coin.name,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      coin.symbol.toUpperCase(),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (market?.marketCapRank != null)
                Chip(label: Text('#${market!.marketCapRank}')),
            ],
          ),
          const SizedBox(height: 24),

          // ---- Live price ----
          const Text('Price', style: TextStyle(color: Colors.grey)),
          if (_loadingPrice)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (price != null) ...[
            Text(
              '\$${price.toStringAsFixed(price < 1 ? 6 : 2)}',
              style:
                  const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
            if (change != null)
              Text(
                '${change >= 0 ? '+' : ''}${change.toStringAsFixed(2)}% (24h)',
                style: TextStyle(
                  color: change >= 0 ? Colors.green : Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ] else
            Text(
              _priceError ?? 'Price could not be loaded.',
              style: const TextStyle(color: Colors.grey),
            ),
          const SizedBox(height: 24),

          // ---- Your balance: amount + dollar value (jaise dusre wallets) ----
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.teal.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Your balance',
                    style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 4),
                Text(
                  '${balance.toStringAsFixed(4)} ${coin.symbol.toUpperCase()}',
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold),
                ),
                Text(
                  usdValue != null
                      ? '\$${usdValue.toStringAsFixed(2)}'
                      : balance > 0
                          ? 'Dollar value could not be loaded.'
                          : '\$0.00',
                  style: const TextStyle(fontSize: 16, color: Colors.grey),
                ),
                if (balance <= 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'You don\'t hold this coin yet.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ---- Networks: Receive / Send ----
          const Text(
            'Networks',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (supported.isEmpty) ...[
            const Text(
              'This coin is not on Tron, Ethereum or BNB Smart Chain — '
              'only its price is shown here. Balance, Receive and Send '
              'need chain support, which this wallet does not have for '
              'this coin.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ] else
            ...supported.map((token) {
              final chainId = _chainIdFor(token);
              final rowBalance = _balanceFor(token);
              final canSend =
                  !token.quoteOnly && chainId == widget.currentChainId && balance > 0;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              token.network,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          Text(
                            rowBalance != null
                                ? '${rowBalance.toStringAsFixed(4)} ${token.symbol}'
                                : '—',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      if (token.contractAddress != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Contract: ${token.contractAddress}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey),
                        ),
                      ],
                      if (token.quoteOnly) ...[
                        const SizedBox(height: 8),
                        Text(
                          token.quoteOnlyReason ??
                              'Only the price is shown for this coin — its chain is not supported in this wallet.',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey),
                        ),
                      ] else ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ReceiveScreen(
                                        address: _addressFor(token),
                                        network:
                                            _receiveNetworkFor(token),
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.arrow_downward,
                                    size: 18),
                                label: const Text('Receive'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: canSend
                                    ? () {
                                        Navigator.of(context).pop(
                                          CoinSendRequest(
                                            chainId: chainId,
                                            tokenId: token.id,
                                          ),
                                        );
                                      }
                                    : null,
                                icon: const Icon(Icons.arrow_upward,
                                    size: 18),
                                label: const Text('Send'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.teal,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!canSend)
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text(
                              'Send needs a balance on this network (switch network on Home to see other balances).',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 24),

          // ---- Scam warning ----
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Anyone can create a token with a similar name — always '
              'verify the contract address before sending. This list comes '
              'from CoinGecko and may include fake tokens.',
              style: TextStyle(color: Colors.orange, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
