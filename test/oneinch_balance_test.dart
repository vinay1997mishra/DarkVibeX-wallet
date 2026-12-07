// Tests: 1inch Balance API parsers + fallback helpers.
// Koi network call nahi — sab pure parsing/maths hain, isliye ye tests
// bina internet aur bina API key ke chalte hain.

import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/config.dart';
import 'package:usdt_wallet_app/services/oneinch_service.dart';

void main() {
  group('1inch balance parsing', () {
    test('token address -> smallest units parse hote hain', () {
      final balances = OneInchService.parseBalances({
        '0xdac17f958d2ee523a2206206994597c13d831ec7': '5000000',
        '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee':
            '1000000000000000000',
      });
      expect(balances['0xdac17f958d2ee523a2206206994597c13d831ec7'],
          BigInt.from(5000000));
      expect(balances['0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee'],
          BigInt.parse('1000000000000000000'));
    });

    test('zero balances filter hote hain', () {
      final balances = OneInchService.parseBalances({
        '0x0327112423f3a68efdf1fcf402f6c5cb9f7c33fd': '0',
        '0xdac17f958d2ee523a2206206994597c13d831ec7': '5000000',
      });
      expect(balances.length, 1);
      expect(
          balances.containsKey(
              '0x0327112423f3a68efdf1fcf402f6c5cb9f7c33fd'),
          isFalse);
    });

    test('keys lowercase hoti hain, galat values skip hoti hain', () {
      final balances = OneInchService.parseBalances({
        '0xDAC17F958D2EE523A2206206994597C13D831EC7': '5000000',
        '0x111111111117dc0aa78b770fa6a738034120c302': 'not-a-number',
        '0x222222222217dc0aa78b770fa6a738034120c302': '',
      });
      expect(balances.length, 1);
      expect(balances['0xdac17f958d2ee523a2206206994597c13d831ec7'],
          BigInt.from(5000000));
    });

    test('khaali map se khaali result', () {
      expect(OneInchService.parseBalances({}), isEmpty);
    });
  });

  group('balanceAsDouble', () {
    test('USDT 6 decimals: 5000000 -> 5.0', () {
      final balances = OneInchService.parseBalances({
        '0xdac17f958d2ee523a2206206994597c13d831ec7': '5000000',
      });
      expect(
        OneInchService.balanceAsDouble(
          balances,
          '0xdac17f958d2ee523a2206206994597c13d831ec7',
          6,
        ),
        5.0,
      );
    });

    test('native ETH 18 decimals: 1 ETH', () {
      final balances = OneInchService.parseBalances({
        '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee':
            '1000000000000000000',
      });
      expect(
        OneInchService.balanceAsDouble(
          balances,
          OneInchService.nativeTokenAddress,
          18,
        ),
        1.0,
      );
    });

    test('address case-insensitive, na mile to 0', () {
      final balances = OneInchService.parseBalances({
        '0xdac17f958d2ee523a2206206994597c13d831ec7': '5000000',
      });
      expect(
        OneInchService.balanceAsDouble(
          balances,
          '0xDAC17F958D2EE523A2206206994597C13D831EC7',
          6,
        ),
        5.0,
      );
      expect(
        OneInchService.balanceAsDouble(
          balances,
          '0x0000000000000000000000000000000000000000',
          18,
        ),
        0,
      );
    });
  });

  group('getBalances bina key ke', () {
    test('key set nahi ho to Exception (kabhi fake balance nahi)', () async {
      // Tests me --dart-define nahi hota, isliye key khaali hai.
      expect(OneInchConfig.isConfigured, isFalse);
      final service = OneInchService();
      expect(
        () => service.getBalances(
          chainId: 1,
          walletAddress: '0x1111111111111111111111111111111111111111',
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}
