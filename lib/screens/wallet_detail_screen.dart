// Wallet detail — ek wallet ka FULL wallet.
//
// My Wallets list me ek wallet par tap karne se khulta hai (Mr. Wrong,
// 2026-12-07: "Haa fir ek wallet per tap kar ke uska full wallet open
// ho send receive option ke sath").
//
// Is screen par: wallet ka naam, saari chains ka total USD, Tron /
// Ethereum / BSC chain chips, har chain ka balance (coins), recent
// transactions (top 5), aur Send + Receive buttons — isi wallet se.
//
// Send karne se pehle switchWallet() pakka kiya jata hai (idempotent),
// taaki signing keys hamesha isi wallet ki hon — chahe user ne beech
// me dusra wallet active kar liya ho.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';
import '../models/transaction_model.dart';
import '../services/coingecko_service.dart';
import '../services/evm_service.dart';
import '../services/evm_tx_status_service.dart';
import '../services/oneinch_service.dart';
import '../services/multi_wallet_service.dart';
import '../services/token_list.dart';
import '../services/trongrid_service.dart';
import '../services/tx_status_service.dart';
import '../utils/format.dart';
import '../widgets/status_chip.dart';
import 'evm_send_screen.dart';
import 'history_screen.dart';
import 'receive_screen.dart';
import 'send_screen.dart';

enum _DetailChain { tron, ethereum, bsc }

class WalletDetailScreen extends StatefulWidget {
  final WalletEntry wallet;

  const WalletDetailScreen({super.key, required this.wallet});

  @override
  State<WalletDetailScreen> createState() => _WalletDetailScreenState();
}

class _WalletDetailScreenState extends State<WalletDetailScreen> {
  final _multi = MultiWalletService();
  final _tron = TronGridService();
  final _coingecko = CoinGeckoService();
  final _txStatus = TxStatusService();
  final _evmTxStatus = EvmTxStatusService();

  _DetailChain _chain = _DetailChain.tron;
  bool _loading = true;
  bool _changed = false;
  String? _error;

  double _tronUsdt = 0;
  double _tronTrx = 0;
  List<Trc20Transfer> _tronHistory = [];
  List<Trc20Transfer> _pendingTron = [];

  double _ethNative = 0;
  Map<String, double> _ethTokens = {};
  List<EvmTx> _ethHistory = [];
  double _bscNative = 0;
  Map<String, double> _bscTokens = {};
  List<EvmTx> _bscHistory = [];
  List<EvmPendingTx> _pendingEvm = [];

  Map<String, double> _prices = {};

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadAll();
    // Har 30 second me balance quietly refresh (Home jaisa).
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _refreshQuietly();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  EvmChainConfig get _evmChainConfig => _chain == _DetailChain.ethereum
      ? EthereumConfig.chain
      : BscConfig.chain;

  List<TokenInfo> get _evmTokens {
    final ids = _chain == _DetailChain.ethereum
        ? const {'ETH', 'USDT-ERC20', 'SHIB'}
        : const {'BNB', 'USDT-BEP20'};
    return curatedTokens.where((t) => ids.contains(t.id)).toList();
  }

  Map<String, double> get _evmTokenBalances =>
      _chain == _DetailChain.ethereum ? _ethTokens : _bscTokens;

  double get _evmNativeBalance =>
      _chain == _DetailChain.ethereum ? _ethNative : _bscNative;

  List<EvmTx> get _evmHistory =>
      _chain == _DetailChain.ethereum ? _ethHistory : _bscHistory;

  double get _totalUsd {
    final tether = _prices['tether'] ?? 1.0;
    final tronP = _prices['tron'] ?? 0.0;
    final ethP = _prices['ethereum'] ?? 0.0;
    final bnbP = _prices['binancecoin'] ?? 0.0;
    final usdtErc = _ethTokens['USDT-ERC20'] ?? 0;
    final usdtBep = _bscTokens['USDT-BEP20'] ?? 0;
    return _tronUsdt * tether +
        _tronTrx * tronP +
        _ethNative * ethP +
        usdtErc * tether +
        _bscNative * bnbP +
        usdtBep * tether;
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _refreshQuietly();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _refreshQuietly() async {
    try {
      await Future.wait([
        _loadTron(),
        _loadEvmChain(isEth: true),
        _loadEvmChain(isEth: false),
        _loadPrices(),
      ]);
    } catch (_) {
      if (!mounted) return;
      // Raw exception text (host, errno, uri) screen par kabhi mat
      // dikhao — chhota friendly message hi dikhta hai.
      setState(() => _error = 'Balance load nahi hua — dobara try karo.');
      return;
    }
    if (!mounted) return;
    setState(() => _error = null);
  }

  Future<void> _loadPrices() async {
    try {
      final markets = await _coingecko.fetchMarkets(
        ids: const ['tether', 'tron', 'ethereum', 'binancecoin'],
      );
      _prices = {for (final m in markets) m.id: m.currentPrice};
    } catch (_) {
      // Price na mile to balance phir bhi dikhega (USD total 0 hoga).
    }
  }

  Future<void> _loadTron() async {
    final address = widget.wallet.tronAddress;
    try {
      final usdt = await _tron.getUsdtBalance(address);
      final trx = await _tron.getTrxBalance(address);
      final history = await _tron.getTrc20History(address, limit: 5);
      _tronUsdt = usdt;
      _tronTrx = trx;
      _tronHistory = history;
    } catch (_) {
      // Network fail ho to purana balance hi dikhega.
    }
  }

  Future<void> _loadEvmChain({required bool isEth}) async {
    final service = isEth ? EvmService.ethereum() : EvmService.bsc();
    final address = widget.wallet.evmAddress;
    final ids = isEth
        ? const {'ETH', 'USDT-ERC20', 'SHIB'}
        : const {'BNB', 'USDT-BEP20'};
    final tokens =
        curatedTokens.where((t) => ids.contains(t.id)).toList();
    var native = 0.0;
    var nativeFailed = false;
    final balances = <String, double>{};
    final failedTokens = <TokenInfo>[];
    try {
      native = await service.getNativeBalance(address);
    } catch (_) {
      nativeFailed = true;
    }
    for (final token in tokens) {
      final contract = token.contractAddress;
      if (contract == null) continue;
      try {
        balances[token.id] = await service.getTokenBalance(
          contract,
          address,
          token.decimals,
        );
      } catch (_) {
        balances[token.id] = 0;
        failedTokens.add(token);
      }
    }
    // Primary (RPC) fail ho to 1inch Balance API backup — ek hi call
    // se native + saare failed tokens bhar lo. Primary kaam kare to
    // ye call hoti hi nahi (extra calls nahi).
    if (nativeFailed || failedTokens.isNotEmpty) {
      try {
        final fallback = await service.getBalancesFallback(address);
        if (nativeFailed) {
          native = OneInchService.balanceAsDouble(
            fallback,
            OneInchService.nativeTokenAddress,
            18,
          );
        }
        for (final token in failedTokens) {
          balances[token.id] = OneInchService.balanceAsDouble(
            fallback,
            token.contractAddress!,
            token.decimals,
          );
        }
      } catch (_) {
        // Backup bhi fail ho to 0 hi rehta hai (pehle jaisa behavior).
      }
    }
    // History testnet par kabhi kabhi nahi milti (BSC testnet V2 free
    // tier par nahi hai) — fail ho to khaali list, screen nahi rukti.
    List<EvmTx> history = [];
    try {
      history = await service.getHistory(address);
    } catch (_) {}
    if (isEth) {
      _ethNative = native;
      _ethTokens = balances;
      _ethHistory = history.take(5).toList();
    } else {
      _bscNative = native;
      _bscTokens = balances;
      _bscHistory = history.take(5).toList();
    }
  }

  Future<void> _openSend() async {
    // Signing keys isi wallet ki hon — pehle switch pakka karo.
    await _multi.switchWallet(widget.wallet.id);
    if (!mounted) return;
    if (_chain == _DetailChain.tron) {
      final result = await Navigator.of(context).push<SendResult>(
        MaterialPageRoute(
          builder: (_) => SendScreen(
            fromAddress: widget.wallet.tronAddress,
            usdtBalance: _tronUsdt,
            trxBalance: _tronTrx,
          ),
        ),
      );
      if (result == null || !mounted) return;
      final pending = Trc20Transfer.pending(
        txId: result.txId,
        from: widget.wallet.tronAddress,
        to: result.toAddress,
        value: BigInt.from((result.amount * 1000000).round()),
        isRecoveryRedirect: result.isRecoveryRedirect,
        originalAddress: result.originalAddress,
        intendedNetwork: result.intendedNetwork,
        recoveryReason: result.recoveryReason,
      );
      await _txStatus.savePendingTx(pending);
      if (!mounted) return;
      setState(() {
        _pendingTron.insert(0, pending);
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sent! Status: Pending — your balance will update automatically once it is confirmed.',
          ),
        ),
      );
      await _refreshQuietly();
      return;
    }
    final chain = _evmChainConfig;
    final result = await Navigator.of(context).push<EvmSendResult>(
      MaterialPageRoute(
        builder: (_) => EvmSendScreen(
          chain: chain,
          fromAddress: widget.wallet.evmAddress,
          nativeBalance: _evmNativeBalance,
          tokenBalances: _evmTokenBalances,
          tokens: _evmTokens,
          initialTokenId: null,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final pending = EvmPendingTx(
      txHash: result.txHash,
      chainId: chain.id,
      to: result.toAddress,
      amount: result.amount,
      symbol: result.symbol,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _evmTxStatus.savePendingTx(pending);
    if (!mounted) return;
    setState(() {
      _pendingEvm.insert(0, pending);
      _changed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Sent! Status: Pending — your balance will update automatically once it is confirmed.',
        ),
      ),
    );
    await _refreshQuietly();
  }

  void _openReceive() {
    final network = _chain == _DetailChain.tron
        ? ReceiveNetwork.tron
        : _chain == _DetailChain.ethereum
            ? ReceiveNetwork.ethereum
            : ReceiveNetwork.bsc;
    final address = _chain == _DetailChain.tron
        ? widget.wallet.tronAddress
        : widget.wallet.evmAddress;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReceiveScreen(address: address, network: network),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.wallet.name),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadAll,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.red.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    // ---- Total balance (saari chains) ----
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total balance',
                            style: TextStyle(fontSize: 14),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '\$${_totalUsd.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Tron: ${shortAddress(widget.wallet.tronAddress)}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                          ),
                          Text(
                            'Ethereum / BSC: ${shortAddress(widget.wallet.evmAddress)}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // ---- Chain chips ----
                    Row(
                      children: [
                        _chainChip(_DetailChain.tron, 'Tron'),
                        const SizedBox(width: 8),
                        _chainChip(_DetailChain.ethereum, 'Ethereum'),
                        const SizedBox(width: 8),
                        _chainChip(_DetailChain.bsc, 'BSC'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // ---- Balance card (current chain) ----
                    if (_chain == _DetailChain.tron)
                      _tronBalanceCard()
                    else
                      _evmBalanceCard(),
                    const SizedBox(height: 16),
                    // ---- Send / Receive ----
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _openSend,
                            icon: const Icon(Icons.arrow_upward),
                            label: const Text('Send'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _openReceive,
                            icon: const Icon(Icons.arrow_downward),
                            label: const Text('Receive'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    // ---- Recent transactions ----
                    Row(
                      children: [
                        const Text(
                          'Recent transactions',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        if (_chain == _DetailChain.tron)
                          TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => HistoryScreen(
                                    address: widget.wallet.tronAddress,
                                  ),
                                ),
                              );
                            },
                            child: const Text('View all'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_chain == _DetailChain.tron)
                      ..._tronRecentTiles()
                    else
                      ..._evmRecentTiles(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _chainChip(_DetailChain chain, String label) {
    final selected = _chain == chain;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: Colors.teal.withValues(alpha: 0.2),
      onSelected: (_) {
        if (selected) return;
        setState(() => _chain = chain);
      },
    );
  }

  Widget _tronBalanceCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('USDT Balance', style: TextStyle(fontSize: 14)),
          Text(
            formatUsdt(_tronUsdt),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text('TRX: ${formatUsdt(_tronTrx)}'),
        ],
      ),
    );
  }

  Widget _evmBalanceCard() {
    final nativeSymbol =
        _chain == _DetailChain.ethereum ? 'ETH' : 'BNB';
    final rows = <Widget>[
      Text('$nativeSymbol: ${formatUsdt(_evmNativeBalance)}'),
    ];
    for (final token in _evmTokens) {
      if (token.contractAddress == null) continue;
      final balance = _evmTokenBalances[token.id] ?? 0;
      rows.add(Text('${token.symbol}: ${formatUsdt(balance)}'));
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$nativeSymbol Balance',
            style: const TextStyle(fontSize: 14),
          ),
          Text(
            formatUsdt(_evmNativeBalance),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...rows,
        ],
      ),
    );
  }

  List<Widget> _tronRecentTiles() {
    final tiles = <Widget>[];
    for (final tx in _pendingTron) {
      tiles.add(_tronTile(tx));
    }
    if (_tronHistory.isEmpty && _pendingTron.isEmpty) {
      tiles.add(
        const Text(
          'No transactions yet.',
          style: TextStyle(color: Colors.grey),
        ),
      );
      return tiles;
    }
    for (final tx in _tronHistory) {
      tiles.add(_tronTile(tx));
    }
    return tiles;
  }

  Widget _tronTile(Trc20Transfer tx) {
    final address = widget.wallet.tronAddress;
    final isOut = tx.from.toLowerCase() == address.toLowerCase();
    final amount =
        tx.value.toDouble() / math.pow(10, tx.decimals);
    return ListTile(
      leading: Icon(
        isOut ? Icons.arrow_upward : Icons.arrow_downward,
        color: isOut ? Colors.red : Colors.green,
      ),
      title: Text(
        '${isOut ? '-' : '+'}${formatUsdt(amount)} ${tx.symbol}',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        '${isOut ? 'To' : 'From'} ${shortAddress(isOut ? tx.to : tx.from)}'
        '${tx.isRecoveryRedirect ? ' • Recovery redirect' : ''}\n'
        '${formatDateTime(tx.timestampMs)}',
      ),
      trailing: StatusChip(status: tx.status),
      isThreeLine: true,
    );
  }

  List<Widget> _evmRecentTiles() {
    final tiles = <Widget>[];
    for (final tx in _pendingEvm) {
      tiles.add(
        ListTile(
          leading: const Icon(Icons.hourglass_top, color: Colors.orange),
          title: Text(
            '-${formatUsdt(tx.amount)} ${tx.symbol}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            'To ${shortAddress(tx.to)}\n'
            '${formatDateTime(tx.timestampMs)}',
          ),
          trailing: const StatusChip(status: TxStatus.pending),
          isThreeLine: true,
        ),
      );
    }
    if (_evmHistory.isEmpty && _pendingEvm.isEmpty) {
      tiles.add(
        const Text(
          'No transactions yet.',
          style: TextStyle(color: Colors.grey),
        ),
      );
      return tiles;
    }
    for (final tx in _evmHistory) {
      tiles.add(_evmTile(tx));
    }
    return tiles;
  }

  Widget _evmTile(EvmTx tx) {
    final address = widget.wallet.evmAddress;
    final isOut = tx.isOutgoing(address);
    final symbol = tx.tokenSymbol ??
        (_chain == _DetailChain.ethereum ? 'ETH' : 'BNB');
    final amount = tx.tokenValue ?? tx.value;
    return ListTile(
      leading: Icon(
        isOut ? Icons.arrow_upward : Icons.arrow_downward,
        color: isOut ? Colors.red : Colors.green,
      ),
      title: Text(
        '${isOut ? '-' : '+'}${formatUsdt(amount)} $symbol',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        '${isOut ? 'To' : 'From'} ${shortAddress(isOut ? tx.to : tx.from)}\n'
        '${formatDateTime(tx.timestampSec * 1000)}',
      ),
      trailing: StatusChip(
        status: tx.isError ? TxStatus.failed : TxStatus.confirmed,
      ),
      isThreeLine: true,
    );
  }
}
