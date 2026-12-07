// Tests: 1inch Swap API parsers + amount helpers.
// Koi network call nahi — sab pure parsing/maths hain, isliye ye tests
// bina internet aur bina API key ke chalte hain.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/services/oneinch_service.dart';

void main() {
  group('1inch quote parsing', () {
    test('dstAmount + dstToken decimals parse hote hain', () {
      final quote = OneInchService.parseQuote({
        'dstAmount': '62131879850006790961',
        'srcToken': {
          'address': '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
          'symbol': 'ETH',
          'decimals': 18,
        },
        'dstToken': {
          'address': '0x111111111117dc0aa78b770fa6a738034120c302',
          'symbol': '1INCH',
          'decimals': 18,
        },
      });
      expect(quote.dstAmountSmallest,
          BigInt.parse('62131879850006790961'));
      expect(quote.dstDecimals, 18);
    });

    test('dstAmount 0 ho to quote nahi milta (liquidity nahi)', () {
      expect(
        () => OneInchService.parseQuote({'dstAmount': '0'}),
        throwsA(isA<Exception>()),
      );
    });

    test('dstAmount missing ho to quote nahi milta', () {
      expect(
        () => OneInchService.parseQuote({}),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('1inch swap tx parsing', () {
    test('tx to/data/value/gas parse hote hain', () {
      final parsed = OneInchService.parseSwapTx({
        'dstAmount': '1000000000000000000',
        'tx': {
          'from': '0x1111111111111111111111111111111111111111',
          'to': '0x1111111254eeb25477b68fb85ed929f73a960582',
          'data': '0x0502b1c50000',
          'value': '10000000000000000',
          'gasPrice': '6994090150',
          'gas': 121363,
        },
      });
      expect(parsed.tx.to, '0x1111111254eeb25477b68fb85ed929f73a960582');
      expect(parsed.tx.data, '0x0502b1c50000');
      expect(parsed.tx.valueWei, BigInt.parse('10000000000000000'));
      expect(parsed.tx.gasLimit, BigInt.from(121363));
      expect(parsed.tx.gasPriceWei, BigInt.parse('6994090150'));
      expect(parsed.dstAmountSmallest, BigInt.parse('1000000000000000000'));
    });

    test('tx missing ho to swap data nahi milta', () {
      expect(
        () => OneInchService.parseSwapTx({'dstAmount': '1'}),
        throwsA(isA<Exception>()),
      );
    });

    test('dataBytes: 0x hex se sahi bytes bante hain', () {
      final parsed = OneInchService.parseSwapTx({
        'dstAmount': '1',
        'tx': {
          'to': '0x1111111254eeb25477b68fb85ed929f73a960582',
          'data': '0x0502b1c5',
          'value': '0',
        },
      });
      expect(parsed.tx.dataBytes,
          Uint8List.fromList([0x05, 0x02, 0xb1, 0xc5]));
    });
  });

  group('1inch allowance + approve parsing', () {
    test('allowance string se BigInt banta hai', () {
      expect(
        OneInchService.parseAllowance({'allowance': '1000000'}),
        BigInt.from(1000000),
      );
      expect(
        OneInchService.parseAllowance({'allowance': '0'}),
        BigInt.zero,
      );
    });

    test('approve tx: to/data parse, value hamesha 0', () {
      final tx = OneInchService.parseApproveTx({
        'data': '0x095ea7b30000',
        'gasPrice': '6994090150',
        'to': '0xdac17f958d2ee523a2206206994597c13d831ec7',
        'value': '0',
      });
      expect(tx.to, '0xdac17f958d2ee523a2206206994597c13d831ec7');
      expect(tx.data, '0x095ea7b30000');
      expect(tx.valueWei, BigInt.zero);
      expect(tx.gasPriceWei, BigInt.parse('6994090150'));
    });
  });

  group('Amount helpers (smallest units)', () {
    test('1.5 USDT 6 decimals = 1500000', () {
      expect(
        OneInchService.toSmallestUnits(1.5, 6),
        BigInt.from(1500000),
      );
    });

    test('0.01 ETH 18 decimals = 10000000000000000', () {
      expect(
        OneInchService.toSmallestUnits(0.01, 18),
        BigInt.parse('10000000000000000'),
      );
    });

    test('1500000 smallest / 6 decimals = 1.5', () {
      expect(
        OneInchService.fromSmallestUnits(BigInt.from(1500000), 6),
        closeTo(1.5, 0.000001),
      );
    });

    test('round-trip: amount -> smallest -> amount', () {
      const amount = 123.456;
      final smallest = OneInchService.toSmallestUnits(amount, 6);
      expect(
        OneInchService.fromSmallestUnits(smallest, 6),
        closeTo(amount, 0.000001),
      );
    });
  });
}
