// My Wallets — Binance jaisi wallet list: ek hi screen par saare wallets.
//
// Mr. Wrong (2026-12-07): "Wallet ek baar hi banna chahiye na fir usme
// show saare wallet hone chahiye" + "Jaise binance me saare wallet
// dikhte hain" + "Haa fir ek wallet per tap kar ke uska full wallet
// open ho send receive option ke sath".
//
// Har wallet card par: naam + Active chip + Tron/EVM address (short) +
// total USD balance (Tron + Ethereum + BSC). Tap karo to us wallet ka
// full wallet khulta hai (WalletDetailScreen — balance, coins,
// transactions + Send + Receive). "+" se naya wallet banao ya seed
// phrase se import karo. Rename / Delete bhi yahin se.
//
// SECURITY: yahan sirf naam + address + balance dikhta hai — seed phrase
// ya private key kabhi nahi. Switch karte hi MultiWalletService active
// wallet ki keys legacy keys me mirror kar deta hai, taaki Send screens
// usi wallet se sign karein.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/coingecko_service.dart';
import '../services/evm_service.dart';
import '../services/multi_wallet_service.dart';
import '../services/token_list.dart';
import '../services/trongrid_service.dart';
import '../utils/format.dart';
import 'create_wallet_screen.dart';
import 'delete_wallet_screen.dart';
import 'import_wallet_screen.dart';
import 'wallet_detail_screen.dart';

class WalletsScreen extends StatefulWidget {
  const WalletsScreen({super.key});

  @override
  State<WalletsScreen> createState() => _WalletsScreenState();
}

class _WalletsScreenState extends State<WalletsScreen> {
  final _multi = MultiWalletService();
  final _tron = TronGridService();
  final _coingecko = CoinGeckoService();

  List<WalletEntry> _wallets = [];
  String? _activeId;
  Map<String, double> _totals = {};
  bool _loading = true;
  bool _totalsLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _multi.ensureMigrated();
      final wallets = await _multi.listWallets();
      final activeId = await _multi.activeWalletId();
      if (!mounted) return;
      setState(() {
        _wallets = wallets;
        _activeId = activeId;
        _loading = false;
      });
      await _loadTotals();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  /// Har wallet ka total USD (Tron + Ethereum + BSC) — ek hi CoinGecko
  /// price call, phir saare wallets parallel. Ek wallet fail ho to uska
  /// total 0 (list nahi rukti).
  Future<void> _loadTotals() async {
    if (_wallets.isEmpty) return;
    setState(() => _totalsLoading = true);
    try {
      final markets = await _coingecko.fetchMarkets(
        ids: const ['tether', 'tron', 'ethereum', 'binancecoin'],
      );
      final price = <String, double>{
        for (final m in markets) m.id: m.currentPrice
      };
      final tether = price['tether'] ?? 1.0;
      final tronP = price['tron'] ?? 0.0;
      final ethP = price['ethereum'] ?? 0.0;
      final bnbP = price['binancecoin'] ?? 0.0;
      final results = await Future.wait(
        _wallets.map((w) => _totalFor(w, tether, tronP, ethP, bnbP)),
      );
      if (!mounted) return;
      setState(() {
        _totals = {
          for (var i = 0; i < _wallets.length; i++) _wallets[i].id: results[i]
        };
        _totalsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _totalsLoading = false);
    }
  }

  Future<double> _totalFor(
    WalletEntry w,
    double tether,
    double tronP,
    double ethP,
    double bnbP,
  ) async {
    double usdtTron = 0, trx = 0, eth = 0, usdtErc = 0, bnb = 0, usdtBep = 0;
    try {
      usdtTron = await _tron.getUsdtBalance(w.tronAddress);
    } catch (_) {}
    try {
      trx = await _tron.getTrxBalance(w.tronAddress);
    } catch (_) {}
    try {
      eth = await EvmService.ethereum().getNativeBalance(w.evmAddress);
    } catch (_) {}
    try {
      bnb = await EvmService.bsc().getNativeBalance(w.evmAddress);
    } catch (_) {}
    try {
      final usdtErc20 =
          curatedTokens.firstWhere((t) => t.id == 'USDT-ERC20');
      if (usdtErc20.contractAddress != null) {
        usdtErc = await EvmService.ethereum().getTokenBalance(
          usdtErc20.contractAddress!,
          w.evmAddress,
          usdtErc20.decimals,
        );
      }
    } catch (_) {}
    try {
      final usdtBep20 =
          curatedTokens.firstWhere((t) => t.id == 'USDT-BEP20');
      if (usdtBep20.contractAddress != null) {
        usdtBep = await EvmService.bsc().getTokenBalance(
          usdtBep20.contractAddress!,
          w.evmAddress,
          usdtBep20.decimals,
        );
      }
    } catch (_) {}
    return usdtTron * tether +
        trx * tronP +
        eth * ethP +
        usdtErc * tether +
        bnb * bnbP +
        usdtBep * tether;
  }

  double get _grandTotal =>
      _totals.values.fold(0.0, (sum, value) => sum + value);

  /// Tap par: pehle switch karo (signing keys us wallet ki ho jayein),
  /// phir uska full wallet kholo. Wapas aane par balance badla ho to
  /// list reload karo.
  Future<void> _openWallet(WalletEntry wallet) async {
    try {
      await _multi.switchWallet(wallet.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _activeId = wallet.id);
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WalletDetailScreen(wallet: wallet),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _openAdd() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle, color: Colors.teal),
              title: const Text('Create new wallet'),
              subtitle:
                  const Text('A new seed phrase will be generated'),
              onTap: () async {
                final created =
                    await Navigator.of(sheetContext).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        const CreateWalletScreen(isAddMode: true),
                  ),
                );
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop(created);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.input, color: Colors.teal),
              title: const Text('Import existing wallet'),
              subtitle: const Text('Enter its 12-word seed phrase'),
              onTap: () async {
                final imported =
                    await Navigator.of(sheetContext).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        const ImportWalletScreen(isAddMode: true),
                  ),
                );
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop(imported);
                }
              },
            ),
          ],
        ),
      ),
    );
    if (added == true && mounted) await _load();
  }

  Future<void> _rename(WalletEntry wallet) async {
    final controller = TextEditingController(text: wallet.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename wallet'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Wallet name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _multi.renameWallet(wallet.id, name);
    if (mounted) await _load();
  }

  /// Delete page (seed ke saath) kholo; seed na mile to purana dialog.
  Future<bool?> _confirmDeleteWithSeed(WalletEntry wallet) async {
    final isLast = _wallets.length == 1;
    String? mnemonic;
    try {
      mnemonic = await _multi.getMnemonic(wallet.id);
    } catch (_) {
      mnemonic = null;
    }
    if (!mounted) return false;
    if (mnemonic != null && mnemonic.isNotEmpty) {
      return Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => DeleteWalletScreen(
            walletName: wallet.name,
            mnemonic: mnemonic!,
          ),
        ),
      );
    }
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${wallet.name}?'),
        content: Text(
          isLast
              ? 'This is your only wallet. Deleting it removes it from '
                  'this phone. Make sure you have written down its 12-word '
                  'seed phrase — without it, this wallet can never be '
                  'recovered.'
              : 'This wallet will be removed from this phone. Make sure '
                  'you have written down its 12-word seed phrase — '
                  'without it, this wallet can never be recovered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(WalletEntry wallet) async {
    // Delete button tap par seed dikhane wala PAGE khulta hai — user
    // delete karne se pehle is wallet ke 12 words dekh/save kar le.
    final yes = await _confirmDeleteWithSeed(wallet);
    if (yes != true) return;
    final noneLeft = await _multi.deleteWallet(wallet.id);
    if (!mounted) return;
    if (noneLeft) {
      // Aakhri wallet delete hua — Welcome screen par wapas jao.
      Navigator.of(context).pop('deleted-all');
    } else {
      await _load();
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Wallets'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Add wallet',
            onPressed: _openAdd,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // ---- Sab wallets ka total ----
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total balance — all wallets',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '\$${_grandTotal.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${_wallets.length} wallet${_wallets.length == 1 ? '' : 's'}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      // ---- Wallet cards ----
                      for (final wallet in _wallets) ...[
                        _walletCard(wallet),
                        const SizedBox(height: 12),
                      ],
                      // ---- Add wallet ----
                      OutlinedButton.icon(
                        onPressed: _openAdd,
                        icon: const Icon(Icons.add),
                        label: const Text('Add wallet'),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Seed phrases stay only on this phone — never on a server.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _walletCard(WalletEntry wallet) {
    final isActive = wallet.id == _activeId;
    final total = _totals[wallet.id];
    return Card(
      child: InkWell(
        onTap: () => _openWallet(wallet),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      wallet.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (isActive)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Active',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.teal,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'rename') {
                        _rename(wallet);
                      } else if (value == 'delete') {
                        _delete(wallet);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _totalsLoading && total == null
                    ? 'Loading balance...'
                    : '\$${(total ?? 0).toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tron: ${shortAddress(wallet.tronAddress)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    tooltip: 'Copy Tron address',
                    onPressed: () =>
                        _copy(wallet.tronAddress, 'Tron address'),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ethereum / BSC: ${shortAddress(wallet.evmAddress)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    tooltip: 'Copy EVM address',
                    onPressed: () =>
                        _copy(wallet.evmAddress, 'EVM address'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
