// 1inch Swap API (Classic, v6.1) — Ethereum + BNB Smart Chain par swap.
// Bina apne server ke: app seedha 1inch API aur blockchain se baat karta
// hai (jaise abhi Wallet bina server ke chalta hai). Bina company, bina
// KYC, bina GST — DEX aggregator hai, seedha blockchain se kaam hota hai.
//
// TRON NAHI: 1inch Tron support NAHI karta (sirf EVM chains + Solana).
// Tron par swap SunSwap V2 se hi chalta hai (pehle se live hai, wahi
// rahega) — isliye yahan sirf Ethereum (chain 1) aur BSC (chain 56).
//
// FLOW (MetaMask swap jaisa):
//   1. Quote: kitna milega (dstAmount).
//   2. Allowance: router ko token spend karne ki permission hai ya nahi.
//   3. Approve (agar chahiye): token contract par approve tx.
//   4. Swap: 1inch se calldata lo, phone par sign karo, RPC par bhejo.
// 1inch tx broadcast NAHI karta — sign + broadcast app khud karta hai
// (EvmService.sendRawTransaction se).
//
// BALANCE API (v1.2) — backup balance source (Ethereum + BSC):
//   GET /balance/v1.2/{chainId}/balances/{walletAddress} — token
//   address (lowercase) -> balance (smallest units, string). Native
//   coin 0xeeee... address se milta hai. Zero balances bhi aate hain
//   (client-side filter karte hain). Primary balance (RPC/Etherscan)
//   fail ho to hi call hoti hai — primary kaam kare to ek bhi extra
//   call nahi (EvmService.getBalancesFallback dekho).
// Docs: https://business.1inch.com/portal/documentation/apis/balance
// (2026-12-08 ko verify kiya — Balance API v1.2, Bearer auth.)
//
// API KEY: free key 1inch Developer Portal (portal.1inch.dev) se milti
// hai (email se account). Key repo secret ONEINCH_API_KEY me set hoti
// hai aur build me --dart-define se aati hai (build-apk.yml dekho) —
// value kabhi code/chat/file/log me mat likhna.
// Key set nahi ho to quote/swap EXCEPTION deta hai — kabhi fake swap
// nahi, kabhi fake rate nahi (SwapService quote-only par gir jata hai).
//
// Docs: https://business.1inch.com/portal/documentation/apis/swap
// (2026-12-07 ko verify kiya — Swap API v6.1, Bearer auth.)

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config.dart';

/// 1inch /swap ya /approve/transaction se mili transaction — sign karke
/// RPC par bhejni hai (EvmService.sendRawTransaction).
class OneInchTx {
  /// Router ya token contract ka address (0x...).
  final String to;

  /// Calldata (0x... hex).
  final String data;

  /// Native coin value (wei) — approve ke liye hamesha 0, native swap
  /// (ETH/BNB se) ke liye amount hota hai.
  final BigInt valueWei;

  /// 1inch ka gas hint (ho to) — nahi ho to app khud estimate karta hai.
  final BigInt? gasLimit;

  /// 1inch ka gas price hint (wei, ho to).
  final BigInt? gasPriceWei;

  const OneInchTx({
    required this.to,
    required this.data,
    required this.valueWei,
    this.gasLimit,
    this.gasPriceWei,
  });

  /// Calldata bytes (sign karne ke liye).
  Uint8List get dataBytes {
    final hex = data.startsWith('0x') ? data.substring(2) : data;
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

/// /quote se mila expected output (smallest units me).
class OneInchQuote {
  /// Milne wala amount (destination token ki smallest units me).
  final BigInt dstAmountSmallest;

  /// Destination token ke decimals (rate nikaalne ke liye).
  final int dstDecimals;

  const OneInchQuote({
    required this.dstAmountSmallest,
    required this.dstDecimals,
  });
}

class OneInchService {
  OneInchService({http.Client? httpClient})
      : _client = httpClient ?? http.Client();

  final http.Client _client;

  /// Native coin (ETH/BNB) ka 1inch address.
  static const String nativeTokenAddress =
      '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';

  Map<String, String> get _headers =>
      {'Authorization': 'Bearer ${OneInchConfig.apiKey}'};

  void _requireKey() {
    if (!OneInchConfig.isConfigured) {
      throw Exception(
        '1inch API key set nahi hai — swap execute nahi hoga. '
        'Free key: 1inch Developer Portal (portal.1inch.dev) se banao '
        'aur repo secret ONEINCH_API_KEY me set karo.',
      );
    }
  }

  /// Quote: [amount] (smallest units) src dene par kitna dst milega.
  Future<OneInchQuote> getQuote({
    required int chainId,
    required String src,
    required String dst,
    required BigInt amount,
  }) async {
    _requireKey();
    final uri = Uri.parse(
      '${OneInchConfig.baseUrl}/swap/v6.1/$chainId/quote',
    ).replace(queryParameters: {
      'src': src,
      'dst': dst,
      'amount': amount.toString(),
    });
    final res = await _client.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception(_errorMessage(res));
    return parseQuote(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Pure parser — bina network ke test hota hai.
  static OneInchQuote parseQuote(Map<String, dynamic> json) {
    final dstAmount =
        BigInt.tryParse(json['dstAmount']?.toString() ?? '') ?? BigInt.zero;
    if (dstAmount <= BigInt.zero) {
      throw Exception(
        '1inch quote nahi mila — is pair par liquidity nahi hai.',
      );
    }
    final dst = json['dstToken'] as Map<String, dynamic>?;
    final decimals = (dst?['decimals'] as num?)?.toInt() ?? 18;
    return OneInchQuote(
      dstAmountSmallest: dstAmount,
      dstDecimals: decimals,
    );
  }

  /// Swap calldata: 1inch se tx banao (sign + broadcast app karega).
  /// [slippage] percent me hai (1 = 1%). [deadline] unix seconds me.
  Future<({OneInchTx tx, BigInt dstAmountSmallest})> getSwapTx({
    required int chainId,
    required String src,
    required String dst,
    required BigInt amount,
    required String from,
    required double slippage,
    required int deadline,
  }) async {
    _requireKey();
    final uri = Uri.parse(
      '${OneInchConfig.baseUrl}/swap/v6.1/$chainId/swap',
    ).replace(queryParameters: {
      'src': src,
      'dst': dst,
      'amount': amount.toString(),
      'from': from,
      'slippage': _numberParam(slippage),
      'deadline': '$deadline',
    });
    final res = await _client.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception(_errorMessage(res));
    return parseSwapTx(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Pure parser — bina network ke test hota hai.
  static ({OneInchTx tx, BigInt dstAmountSmallest}) parseSwapTx(
    Map<String, dynamic> json,
  ) {
    final txJson = json['tx'] as Map<String, dynamic>?;
    if (txJson == null) {
      throw Exception('1inch swap data nahi mila.');
    }
    final to = txJson['to']?.toString() ?? '';
    final data = txJson['data']?.toString() ?? '';
    if (to.isEmpty || data.isEmpty) {
      throw Exception('1inch swap data adhura hai.');
    }
    final value =
        BigInt.tryParse(txJson['value']?.toString() ?? '0') ?? BigInt.zero;
    final gas = txJson['gas'] == null
        ? null
        : BigInt.tryParse(txJson['gas'].toString());
    final gasPrice = txJson['gasPrice'] == null
        ? null
        : BigInt.tryParse(txJson['gasPrice'].toString());
    final dstAmount =
        BigInt.tryParse(json['dstAmount']?.toString() ?? '') ?? BigInt.zero;
    return (
      tx: OneInchTx(
        to: to,
        data: data,
        valueWei: value,
        gasLimit: gas,
        gasPriceWei: gasPrice,
      ),
      dstAmountSmallest: dstAmount,
    );
  }

  /// Router ko kitna spend karne ki permission hai (smallest units).
  Future<BigInt> getAllowance({
    required int chainId,
    required String tokenAddress,
    required String walletAddress,
  }) async {
    _requireKey();
    final uri = Uri.parse(
      '${OneInchConfig.baseUrl}/swap/v6.1/$chainId/approve/allowance',
    ).replace(queryParameters: {
      'tokenAddress': tokenAddress,
      'walletAddress': walletAddress,
    });
    final res = await _client.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception(_errorMessage(res));
    return parseAllowance(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Pure parser — bina network ke test hota hai.
  static BigInt parseAllowance(Map<String, dynamic> json) {
    return BigInt.tryParse(json['allowance']?.toString() ?? '0') ??
        BigInt.zero;
  }

  /// Approve calldata: router ko [amount] spend karne ki permission.
  /// Amount EXACT hota hai (infinite approve nahi — safe).
  Future<OneInchTx> getApproveTx({
    required int chainId,
    required String tokenAddress,
    required BigInt amount,
  }) async {
    _requireKey();
    final uri = Uri.parse(
      '${OneInchConfig.baseUrl}/swap/v6.1/$chainId/approve/transaction',
    ).replace(queryParameters: {
      'tokenAddress': tokenAddress,
      'amount': amount.toString(),
    });
    final res = await _client.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception(_errorMessage(res));
    return parseApproveTx(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Pure parser — bina network ke test hota hai.
  static OneInchTx parseApproveTx(Map<String, dynamic> json) {
    final to = json['to']?.toString() ?? '';
    final data = json['data']?.toString() ?? '';
    if (to.isEmpty || data.isEmpty) {
      throw Exception('1inch approve data adhura hai.');
    }
    final gasPrice = json['gasPrice'] == null
        ? null
        : BigInt.tryParse(json['gasPrice'].toString());
    return OneInchTx(
      to: to,
      data: data,
      valueWei: BigInt.zero,
      gasPriceWei: gasPrice,
    );
  }

  // ---------------------------------------------------------------------------
  // Balance API (v1.2) — backup balance source
  // ---------------------------------------------------------------------------

  /// Wallet ke saare token balances (chainId + address se).
  /// Returns: token address (lowercase) -> balance (smallest units).
  /// Native coin 0xeeee... key se milta hai. Zero balances filter
  /// karke aate hain (parseBalances dekho).
  /// Sirf backup ke liye — primary RPC/Etherscan fail ho to hi call karo.
  Future<Map<String, BigInt>> getBalances({
    required int chainId,
    required String walletAddress,
  }) async {
    _requireKey();
    final uri = Uri.parse(
      '${OneInchConfig.baseUrl}/balance/v1.2/$chainId/balances/$walletAddress',
    );
    final res = await _client.get(uri, headers: _headers);
    if (res.statusCode != 200) throw Exception(_errorMessage(res));
    return parseBalances(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Pure parser — bina network ke test hota hai.
  /// Keys lowercase hoti hain, values smallest units (string).
  /// Zero ya galat values skip hoti hain.
  static Map<String, BigInt> parseBalances(Map<String, dynamic> json) {
    final out = <String, BigInt>{};
    for (final entry in json.entries) {
      final key = entry.key.toLowerCase();
      final value =
          BigInt.tryParse(entry.value?.toString() ?? '') ?? BigInt.zero;
      if (value <= BigInt.zero) continue;
      out[key] = value;
    }
    return out;
  }

  /// Balances map se ek token ka amount (double) — contract address
  /// ya native (0xeeee...) se, decimals ke hisab se. Na mile to 0.
  /// Pure — bina network ke test hota hai.
  static double balanceAsDouble(
    Map<String, BigInt> balances,
    String tokenAddress,
    int decimals,
  ) {
    final smallest = balances[tokenAddress.toLowerCase()];
    if (smallest == null) return 0;
    return fromSmallestUnits(smallest, decimals);
  }

  /// 1inch error ko chhota friendly message banao.
  String _errorMessage(http.Response res) {
    if (res.statusCode == 401) {
      return '1inch API key galat hai ya set nahi hai (HTTP 401).';
    }
    if (res.statusCode == 429) {
      return '1inch rate limit — thodi der baad try karo (HTTP 429).';
    }
    try {
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final desc = json['description']?.toString();
      if (desc != null && desc.isNotEmpty) return '1inch: $desc';
      final msg = json['message']?.toString();
      if (msg != null && msg.isNotEmpty) return '1inch: $msg';
    } catch (_) {}
    return '1inch quote nahi mila (HTTP ${res.statusCode}).';
  }

  /// Query param ke liye number: 1.0 -> '1', 0.5 -> '0.5'.
  static String _numberParam(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toString();
  }

  // ---------------------------------------------------------------------------
  // Amount helpers — pure, bina network ke test hote hain
  // ---------------------------------------------------------------------------

  /// Double amount -> smallest units (jaise 1.5 USDT 6 decimals = 1500000).
  static BigInt toSmallestUnits(double amount, int decimals) {
    var scaled = amount;
    for (var i = 0; i < decimals; i++) {
      scaled *= 10;
    }
    return BigInt.from(scaled.round());
  }

  /// Smallest units -> double amount.
  static double fromSmallestUnits(BigInt smallest, int decimals) {
    var divisor = 1.0;
    for (var i = 0; i < decimals; i++) {
      divisor *= 10;
    }
    return smallest.toDouble() / divisor;
  }
}
