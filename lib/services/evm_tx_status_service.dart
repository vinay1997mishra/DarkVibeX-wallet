// Watches sent EVM transactions until they turn Confirmed (or Failed).
//
// Tron wale TxStatusService jaisa hi — EVM (Ethereum / BSC) ke liye:
//   1. Send karte hi tx hash phone par "pending" save hota hai.
//   2. Timer har 10 sec me RPC se receipt check karta hai
//      (EvmService.getTxStatus — receipt null = pending, status 0x1 =
//      confirmed, 0x0 = failed). Tron usually 3-10 sec me confirm hota
//      hai; EVM par bhi seconds-minutes lagte hain.
//   3. Confirmed/Failed hote hi timer rukta hai, pending entry delete
//      hoti hai, caller balance + history refresh karta hai.
//   4. App band karke dobara kholo to pending txs storage me rehte hain,
//      Home start par dobara check karta hai.
//
// Koi explorer API key nahi chahiye — receipt seedha public RPC se aati hai.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config.dart';
import '../models/transaction_model.dart';
import 'evm_service.dart';

/// Ek pending EVM send — phone par save rehta hai, app band karne par bhi.
class EvmPendingTx {
  final String txHash;
  final String chainId; // 'ethereum' ya 'bsc'
  final String to;
  final double amount;
  final String symbol;
  final int timestampMs;

  const EvmPendingTx({
    required this.txHash,
    required this.chainId,
    required this.to,
    required this.amount,
    required this.symbol,
    required this.timestampMs,
  });

  Map<String, dynamic> toJson() => {
        'txHash': txHash,
        'chainId': chainId,
        'to': to,
        'amount': amount,
        'symbol': symbol,
        'timestampMs': timestampMs,
      };

  factory EvmPendingTx.fromJson(Map<String, dynamic> json) {
    return EvmPendingTx(
      txHash: json['txHash']?.toString() ?? '',
      chainId: json['chainId']?.toString() ?? 'ethereum',
      to: json['to']?.toString() ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      symbol: json['symbol']?.toString() ?? '',
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class EvmTxStatusService {
  EvmTxStatusService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  /// Check status every 10 seconds (Tron polling jaisa).
  static const Duration pollInterval = Duration(seconds: 10);

  /// Stop polling after ~3 minutes. Uske baad user pull-to-refresh se
  /// status dekh sakta hai — tx storage me rehta hai.
  static const int maxPollAttempts = 18;

  static const _kPendingEvmTxs = 'usdt_pending_evm_txs'; // JSON list

  static EvmChainConfig chainFor(String chainId) =>
      chainId == 'bsc' ? BscConfig.chain : EthereumConfig.chain;

  /// RPC receipt string ('pending' / 'confirmed' / 'failed') → TxStatus.
  /// Pure — bina network ke test hota hai.
  static TxStatus mapStatusString(String status) {
    switch (status) {
      case 'confirmed':
        return TxStatus.confirmed;
      case 'failed':
        return TxStatus.failed;
      default:
        return TxStatus.pending;
    }
  }

  // ---------------------------------------------------------------------------
  // Pending transactions saved on the phone
  // ---------------------------------------------------------------------------

  Future<List<EvmPendingTx>> getPendingTxs() async {
    final raw = await _storage.read(key: _kPendingEvmTxs);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(EvmPendingTx.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> savePendingTx(EvmPendingTx tx) async {
    final current = await getPendingTxs();
    if (current.any((t) => t.txHash == tx.txHash)) return;
    current.add(tx);
    await _storage.write(
      key: _kPendingEvmTxs,
      value: jsonEncode(current.map((t) => t.toJson()).toList()),
    );
  }

  Future<void> removePendingTx(String txHash) async {
    final current = await getPendingTxs();
    current.removeWhere((t) => t.txHash == txHash);
    await _storage.write(
      key: _kPendingEvmTxs,
      value: jsonEncode(current.map((t) => t.toJson()).toList()),
    );
  }

  // ---------------------------------------------------------------------------
  // Status check + polling
  // ---------------------------------------------------------------------------

  /// One status check for [tx] (Pending / Confirmed / Failed).
  Future<TxStatus> fetchStatus(EvmPendingTx tx) async {
    final service = EvmService(chain: chainFor(tx.chainId));
    final status = await service.getTxStatus(tx.txHash);
    return mapStatusString(status);
  }

  /// Polls [tx] every [pollInterval] and calls [onUpdate] on every check.
  /// Stops by itself when the status becomes Confirmed/Failed, or after
  /// [maxPollAttempts] tries. Returns the Timer — cancel it when the
  /// screen is closed (see HomeScreen.dispose).
  Timer pollTxStatus(EvmPendingTx tx, void Function(TxStatus status) onUpdate) {
    var attempts = 0;
    var checking = false;
    return Timer.periodic(pollInterval, (timer) async {
      if (checking) return; // never run two checks at the same time
      checking = true;
      try {
        attempts++;
        final status = await fetchStatus(tx);
        onUpdate(status);
        if (status != TxStatus.pending || attempts >= maxPollAttempts) {
          await removePendingTx(tx.txHash);
          timer.cancel();
        }
      } finally {
        checking = false;
      }
    });
  }
}
