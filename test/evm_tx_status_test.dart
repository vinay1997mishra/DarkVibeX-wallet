// EVM tx status tests — pending tx JSON + receipt status mapping.
// Run with: flutter test
// No network, no secure storage — sirf pure functions + model.

import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/models/transaction_model.dart';
import 'package:usdt_wallet_app/services/evm_tx_status_service.dart';

void main() {
  group('EvmPendingTx JSON round-trip', () {
    test('toJson/fromJson keeps every field', () {
      const tx = EvmPendingTx(
        txHash: '0xabc123',
        chainId: 'ethereum',
        to: '0x0000000000000000000000000000000000000001',
        amount: 1.5,
        symbol: 'ETH',
        timestampMs: 1700000000000,
      );
      final restored = EvmPendingTx.fromJson(tx.toJson());
      expect(restored.txHash, '0xabc123');
      expect(restored.chainId, 'ethereum');
      expect(restored.to, tx.to);
      expect(restored.amount, 1.5);
      expect(restored.symbol, 'ETH');
      expect(restored.timestampMs, 1700000000000);
    });

    test('missing fields fall back to defaults', () {
      final restored = EvmPendingTx.fromJson({});
      expect(restored.txHash, '');
      expect(restored.chainId, 'ethereum');
      expect(restored.amount, 0);
    });
  });

  group('mapStatusString (receipt -> TxStatus)', () {
    test('confirmed / failed / pending', () {
      expect(EvmTxStatusService.mapStatusString('confirmed'),
          TxStatus.confirmed);
      expect(EvmTxStatusService.mapStatusString('failed'), TxStatus.failed);
      expect(EvmTxStatusService.mapStatusString('pending'), TxStatus.pending);
    });

    test('unknown string is pending, never confirmed', () {
      expect(EvmTxStatusService.mapStatusString('weird'), TxStatus.pending);
      expect(EvmTxStatusService.mapStatusString(''), TxStatus.pending);
    });
  });

  group('chainFor', () {
    test('bsc -> BSC chain, ethereum/unknown -> Ethereum chain', () {
      expect(EvmTxStatusService.chainFor('bsc').id, 'bsc');
      expect(EvmTxStatusService.chainFor('ethereum').id, 'ethereum');
      expect(EvmTxStatusService.chainFor('nope').id, 'ethereum');
    });
  });
}
