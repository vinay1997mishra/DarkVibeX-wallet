// EVM send screen — Ethereum / BNB Smart Chain par bhejo.
//
// Ek hi screen dono chains ke liye: native coin (ETH/BNB) ya token
// (USDT ERC20 / SHIB / USDT BEP20). Gas fee hamesha native coin me
// lagti hai (ETH chain par ETH, BSC par BNB) — wo screen par dikhti hai.
// Confirm se pehle chhota popup: address, network, amount, gas fee.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../services/address_validator.dart';
import '../services/evm_service.dart';
import '../services/token_list.dart';
import '../services/wallet_service.dart';

class EvmSendResult {
  final String txHash;
  final String toAddress;
  final double amount;
  final String symbol;

  const EvmSendResult(
    this.txHash, {
    required this.toAddress,
    required this.amount,
    required this.symbol,
  });
}

class EvmSendScreen extends StatefulWidget {
  final EvmChainConfig chain;
  final String fromAddress; // 0x... (ETH aur BNB dono ke liye wahi)
  final double nativeBalance;
  final Map<String, double> tokenBalances; // token id -> balance
  final List<TokenInfo> tokens; // native + tokens, is chain ke

  /// Coin detail se aaye to ye token pehle se select ho (jaise USDT ERC20).
  final String? initialTokenId;

  const EvmSendScreen({
    super.key,
    required this.chain,
    required this.fromAddress,
    required this.nativeBalance,
    required this.tokenBalances,
    required this.tokens,
    this.initialTokenId,
  });

  @override
  State<EvmSendScreen> createState() => _EvmSendScreenState();
}

class _EvmSendScreenState extends State<EvmSendScreen> {
  late final EvmService _service;
  final _walletService = WalletService();
  final _toController = TextEditingController();
  final _amountController = TextEditingController();

  TokenInfo? _selectedToken;
  String? _amountError;
  String? _addressError;
  String? _addressWarning;
  String? _sendError;
  String? _gasNote;
  bool _sending = false;

  TokenInfo get _nativeToken => widget.tokens.firstWhere(
        (t) => t.isNative,
        orElse: () => widget.tokens.first,
      );

  @override
  void initState() {
    super.initState();
    _service = EvmService(chain: widget.chain);
    _selectedToken = _nativeToken;
    // Coin detail se aaye ho to wahi token select karo (agar is chain
    // ke tokens me hai to).
    final initialId = widget.initialTokenId;
    if (initialId != null) {
      for (final t in widget.tokens) {
        if (t.id == initialId) {
          _selectedToken = t;
          break;
        }
      }
    }
    _loadGasNote();
  }

  Future<void> _loadGasNote() async {
    try {
      final gasPrice = await _service.getGasPriceWei();
      final gwei = gasPrice.toDouble() / 1e9;
      if (mounted) {
        setState(() => _gasNote =
            'Gas price right now: ${gwei.toStringAsFixed(1)} Gwei. '
            'Native transfer ~21000 gas, token transfer ~60000-100000 gas. '
            'The fee will be charged in ${widget.chain.gasSymbol}.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _gasNote = 'Could not get the gas price — check your internet.');
      }
    }
  }

  double _balanceOf(TokenInfo token) {
    if (token.isNative) return widget.nativeBalance;
    return widget.tokenBalances[token.id] ?? 0;
  }

  /// Live address check — EIP-55 checksum verify hota hai (validator
  /// ready tha, Send screen se juda nahi tha). Galat checksum ho to
  /// error, bina checksum wale address par warning. Khaali field par
  /// kuch nahi dikhata.
  void _onAddressChanged(String value) {
    final address = value.trim();
    setState(() {
      if (address.isEmpty) {
        _addressError = null;
        _addressWarning = null;
      } else {
        final result = AddressValidator.validateEthereum(address);
        _addressError = result.isValid ? null : result.error;
        _addressWarning = result.isValid ? result.warning : null;
      }
    });
  }

  void _onAmountChanged(String value) {
    final token = _selectedToken;
    final amount = double.tryParse(value);
    setState(() {
      if (token == null) {
        _amountError = null;
      } else if (value.isEmpty) {
        _amountError = null;
      } else if (amount == null || amount <= 0) {
        _amountError = 'Enter a valid amount (more than 0).';
      } else if (amount > _balanceOf(token)) {
        _amountError =
            'This is more than your balance. You have ${_balanceOf(token)} ${token.symbol}.';
      } else {
        _amountError = null;
      }
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    final token = _selectedToken;
    final toAddress = _toController.text.trim();
    final amount = double.tryParse(_amountController.text);
    if (token == null || toAddress.isEmpty || amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter the address and a valid amount.')),
      );
      return;
    }
    // EIP-55 checksum verify — galat checksum wala address yahin rokta hai.
    final validation = AddressValidator.validateEthereum(toAddress);
    if (!validation.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validation.error ?? 'This address is not valid.'),
        ),
      );
      return;
    }
    if (amount > _balanceOf(token)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The amount is more than your balance.')),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm'),
        content: Text(
          '$toAddress • ${widget.chain.displayName} • '
          '$amount ${token.symbol}'
          '${validation.warning != null ? '\n\n${validation.warning}' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Confirm & Send'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final privateKeyHex =
          await _walletService.getEthereumPrivateKeyHex();
      late final String txHash;
      if (token.isNative) {
        txHash = await _service.sendNative(
          fromAddress: widget.fromAddress,
          toAddress: toAddress,
          amount: amount,
          privateKeyHex: privateKeyHex,
        );
      } else {
        txHash = await _service.sendToken(
          contract: token.contractAddress!,
          fromAddress: widget.fromAddress,
          toAddress: toAddress,
          amount: amount,
          decimals: token.decimals,
          privateKeyHex: privateKeyHex,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(EvmSendResult(
        txHash,
        toAddress: toAddress,
        amount: amount,
        symbol: token.symbol,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  void dispose() {
    _toController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final token = _selectedToken;
    return Scaffold(
      appBar: AppBar(
        title: Text('Send on ${widget.chain.displayName}'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Balance: ${widget.nativeBalance.toStringAsFixed(4)} ${widget.chain.gasSymbol} (for gas)',
              style: const TextStyle(color: Colors.grey),
            ),
            if (_gasNote != null) ...[
              const SizedBox(height: 4),
              Text(_gasNote!,
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
            const SizedBox(height: 20),
            const Text('Coin',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
              ),
              child: DropdownButton<TokenInfo>(
                value: token,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: widget.tokens.map((t) {
                  return DropdownMenuItem<TokenInfo>(
                    value: t,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(t.symbol,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold)),
                        Text(t.network,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (t) => setState(() {
                  _selectedToken = t;
                  _amountController.clear();
                  _amountError = null;
                }),
              ),
            ),
            if (token != null) ...[
              const SizedBox(height: 4),
              Text(
                'Balance: ${_balanceOf(token)} ${token.symbol}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
            const SizedBox(height: 20),
            TextField(
              controller: _toController,
              decoration: InputDecoration(
                labelText: "Receiver's address",
                hintText: 'Address starting with 0x...',
                border: const OutlineInputBorder(),
                errorText: _addressError,
              ),
              onChanged: _onAddressChanged,
            ),
            if (_addressWarning != null) ...[
              const SizedBox(height: 4),
              Text(
                _addressWarning!,
                style: const TextStyle(fontSize: 12, color: Colors.orange),
              ),
            ],
            const SizedBox(height: 20),
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: InputDecoration(
                labelText: 'Amount (${token?.symbol ?? ''})',
                border: const OutlineInputBorder(),
                suffix: TextButton(
                  onPressed: token == null
                      ? null
                      : () {
                          _amountController.text =
                              _balanceOf(token).toStringAsFixed(4);
                          _onAmountChanged(_amountController.text);
                        },
                  child: const Text('MAX'),
                ),
                errorText: _amountError,
              ),
              onChanged: _onAmountChanged,
            ),
            const SizedBox(height: 8),
            const Text(
              'If you are sending to a new address for the first time, send a small test amount first.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 24),
            if (_sendError != null) ...[
              Text(_sendError!, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
            ],
            ElevatedButton(
              onPressed: _sending ? null : _send,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _sending
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Send', style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
      ),
    );
  }
}
