// TronGrid endpoint fallback tests.
//
// Vinay ke phone par WiFi DNS lookup fail ho raha tha
// (SocketException: "Failed host lookup: 'nile.trongrid.io'"), jabki
// server up tha. Primary fail ho to request fallback (api.nileex.io)
// par ek baar retry hoti hai; server ka jawab (4xx/5xx) retry nahi hota.
// Run with: flutter test
// No network (MockClient), no real money.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:usdt_wallet_app/config.dart';
import 'package:usdt_wallet_app/models/swap_model.dart';
import 'package:usdt_wallet_app/services/swap_service.dart';
import 'package:usdt_wallet_app/services/token_list.dart';
import 'package:usdt_wallet_app/services/trongrid_endpoint.dart';
import 'package:usdt_wallet_app/services/trongrid_service.dart';

/// Mock client: primary host (nile.trongrid.io) par [primaryError] throw
/// karta hai, fallback host par [byPath] se canned response deta hai.
MockClient _dnsFailClient(Map<String, http.Response> byPath) {
  return MockClient((request) async {
    if (request.url.host == 'nile.trongrid.io') {
      throw const SocketException(
        "Failed host lookup: 'nile.trongrid.io'",
      );
    }
    final res = byPath[request.url.path];
    if (res != null) return res;
    return http.Response('{}', 404);
  });
}

/// ABI-encoded uint256[] (offset + length + values), SunSwap
/// getAmountsOut jaisa jawab banane ke liye.
String _abiUintArray(List<BigInt> values) {
  String word(BigInt v) => v.toRadixString(16).padLeft(64, '0');
  final buf = StringBuffer()
    ..write(word(BigInt.from(32)))
    ..write(word(BigInt.from(values.length)));
  for (final v in values) {
    buf.write(word(v));
  }
  return buf.toString();
}

void main() {
  group('TronConfig.baseUrls', () {
    test('Nile: primary + nileex + trongrid fallback, is order me', () {
      expect(TronConfig.isTestnet, isTrue);
      expect(
        TronConfig.baseUrls,
        [
          'https://nile.trongrid.io',
          'https://api.nileex.io',
          'https://api.trongrid.io',
        ],
      );
    });
  });

  group('tronGridRequest (helper)', () {
    const endpoints = [
      'https://primary.invalid',
      'https://fallback.invalid',
    ];

    test('primary SocketException -> fallback success', () async {
      var calls = 0;
      final res = await tronGridRequest(endpoints, (base) async {
        calls++;
        if (base.contains('primary')) {
          throw const SocketException('Failed host lookup');
        }
        return http.Response('{"ok":true}', 200);
      });
      expect(res.statusCode, 200);
      expect(calls, 2);
    });

    test('primary ClientException -> fallback success', () async {
      var calls = 0;
      final res = await tronGridRequest(endpoints, (base) async {
        calls++;
        if (calls == 1) {
          throw http.ClientException('Connection closed');
        }
        return http.Response('{"ok":true}', 200);
      });
      expect(res.statusCode, 200);
      expect(calls, 2);
    });

    test('primary TimeoutException -> fallback success', () async {
      var calls = 0;
      final res = await tronGridRequest(endpoints, (base) async {
        calls++;
        if (calls == 1) throw TimeoutException('timed out');
        return http.Response('{"ok":true}', 200);
      });
      expect(res.statusCode, 200);
      expect(calls, 2);
    });

    test('dono fail hon to aakhri error throw hota hai', () async {
      expect(
        tronGridRequest(
          endpoints,
          (_) async =>
              throw const SocketException('Failed host lookup'),
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('server 500 ka jawab wapas milta hai, retry nahi hota', () async {
      var calls = 0;
      final res = await tronGridRequest(endpoints, (base) async {
        calls++;
        return http.Response('oops', 500);
      });
      expect(res.statusCode, 500);
      expect(calls, 1);
    });
  });

  group('TronGridService fallback (MockClient)', () {
    test('getTrxBalance: primary DNS fail -> fallback success', () async {
      final client = _dnsFailClient({
        '/wallet/getaccount': http.Response('{"balance":1500000}', 200),
      });
      final api = TronGridService(httpClient: client);
      expect(await api.getTrxBalance('T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb'),
          1.5);
    });

    test('getTrc20History: primary DNS fail -> fallback success', () async {
      final client = _dnsFailClient({
        '/v1/accounts/T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb/transactions/trc20':
            http.Response(
          jsonEncode({
            'data': [
              {
                'transaction_id': 'abc123',
                'from': 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb',
                'to': 'TKgYEz1234567890abcdefNCYi',
                'value': '1000000',
                'token_info': {'symbol': 'USDT', 'decimals': 6},
                'block_timestamp': 1700000000000,
                'confirmed': true,
              },
            ],
          }),
          200,
        ),
      });
      final api = TronGridService(httpClient: client);
      final history = await api.getTrc20History(
        'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb',
      );
      expect(history, hasLength(1));
      expect(history.first.txId, 'abc123');
      expect(history.first.amount, 1.0);
    });

    test('dono endpoints fail hon to error aata hai', () async {
      final client = MockClient((_) async {
        throw const SocketException('Failed host lookup');
      });
      final api = TronGridService(httpClient: client);
      expect(
        api.getTrxBalance('T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb'),
        throwsA(isA<SocketException>()),
      );
    });

    test('server 500 par fallback try nahi hota (ek hi call)', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('error', 500);
      });
      final api = TronGridService(httpClient: client);
      await expectLater(
        api.getTrxBalance('T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb'),
        throwsException,
      );
      expect(calls, 1);
    });
  });

  group('CustomTokenService fallback (MockClient)', () {
    test('getCustomTokenBalance: primary DNS fail -> fallback success',
        () async {
      final client = _dnsFailClient({
        '/wallet/triggerconstantcontract': http.Response(
          jsonEncode({
            'result': {'result': true},
            'constant_result': [
              BigInt.from(1000000).toRadixString(16).padLeft(64, '0'),
            ],
          }),
          200,
        ),
      });
      final service = CustomTokenService(httpClient: client);
      final token = TokenInfo(
        id: 'CUSTOM-TEST',
        symbol: 'TEST',
        name: 'Test',
        coinGeckoId: '',
        decimals: 6,
        contractAddress: 'TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf',
        network: 'TRC20 (custom)',
      );
      final balance = await service.getCustomTokenBalance(
        token,
        'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb',
      );
      expect(balance, 1.0);
    });
  });

  group('SwapService fallback (MockClient)', () {
    test('getQuote: pool quote primary DNS fail -> fallback success',
        () async {
      final client = _dnsFailClient({
        '/wallet/triggerconstantcontract': http.Response(
          jsonEncode({
            'result': {'result': true},
            'constant_result': [
              _abiUintArray([
                BigInt.from(9991000), // amountIn (10 USDT, fee ke baad)
                BigInt.from(50000000), // amountOut (50 TRX)
              ]),
            ],
          }),
          200,
        ),
      });
      final service = SwapService(httpClient: client);
      final from =
          curatedTokens.firstWhere((t) => t.id == 'USDT-TRC20');
      final to = curatedTokens.firstWhere((t) => t.id == 'TRX');
      final quote = await service.getQuote(
        from: from,
        to: to,
        amountIn: 10,
      );
      expect(quote.mode, SwapMode.liveTron);
      expect(quote.isExecutable, isTrue);
      expect(quote.rateSource, contains('SunSwap pool'));
    });
  });
}
