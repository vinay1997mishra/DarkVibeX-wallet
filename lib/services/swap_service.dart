// Swap (Exchange) service — USDT <-> TRX on Tron via SunSwap V2.
//
// Kya kaam karta hai:
//   1. RATE: pehle SunSwap pool se on-chain quote (getAmountsOut), agar
//      pool/quote na mile to CoinGecko price se estimate. Rate ka source
//      hamesha quote me likha hota hai — kabhi andaze se rate nahi dikhata.
//   2. EXECUTE (sirf USDT <-> TRX, Tron par): approve + router swap.
//      Private key sirf phone par sign karne ke liye use hoti hai.
//   3. FEE: 0.09% PERMANENT (config, Vinay final) — USI COIN me kat-ti
//      hai jo swap ho raha hai (USDT swap karo to USDT me, TRX swap
//      karo to TRX me). Fee wallet set ho to fee alag se owner ko bhej
//      di jati hai, nahi to fee ka hissa user ke wallet me hi rehta hai
//      (README dekho — koi fake profit nahi).
//   4. ETH / SHIB / BTC: sirf RATE QUOTE (CoinGecko). Ye Ethereum /
//      Bitcoin network ke coins hain — is Tron-first starter me unka
//      swap execute NAHI hota. Confirm button disabled rehta hai.
//
// ⚠️ ROUTER ADDRESS VERIFY KARO: SunSwap V2 router ka address
// lib/config.dart me hai (sunswapteam repo ki deployment table se).
// Pehle swap se pehle Tronscan par verify kar lo. Address galat hua
// to swap fail hoga — paise nahi jayenge, sirf thodi TRX fee jalegi.
// Nile testnet par pool me liquidity kam ho sakti hai — quote fail
// ho to app "pool not available" dikhayega, kabhi fake success nahi.

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/keccak.dart';

import '../config.dart';
import '../models/swap_model.dart';
import '../models/transaction_model.dart';
import 'direct_swap_service.dart';
import 'evm_service.dart';
import 'oneinch_service.dart';
import 'token_list.dart';
import 'trongrid_endpoint.dart';
import 'trongrid_service.dart';
import 'wallet_service.dart';

class SwapService {
  final TronGridService _api;

  /// HTTP client for the direct TronGrid quote call — tests inject a
  /// mock; production uses a real client. (CoinGecko price calls keep
  /// using the shared client; they are not TronGrid.)
  final http.Client _client;

  /// 1inch client (Ethereum/BSC swap) — tests inject a mock.
  final OneInchService _oneInch;

  SwapService({
    TronGridService? api,
    http.Client? httpClient,
    OneInchService? oneInch,
  })  : _api = api ?? TronGridService(),
        _client = httpClient ?? http.Client(),
        _oneInch = oneInch ?? OneInchService();

  // ---------------------------------------------------------------------------
  // Prices — CoinGecko free API (no key needed, rate-limited)
  // ---------------------------------------------------------------------------

  static const _coinGeckoBase = 'https://api.coingecko.com/api/v3';

  /// USD price har coin ke liye: {'tether': 1.0, 'tron': 0.25, ...}.
  /// CoinGecko ids token_list.dart ke curatedTokens se aate hain.
  Future<Map<String, double>> fetchUsdPrices() async {
    final ids = curatedTokens
        .map((t) => t.coinGeckoId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .join(',');
    final uri = Uri.parse(
      '$_coinGeckoBase/simple/price?ids=$ids&vs_currencies=usd',
    );
    final res = await http.get(uri);
    if (res.statusCode != 200) {
      throw Exception(
        'Could not fetch the rate (CoinGecko HTTP ${res.statusCode}). Check your internet and try again in a little while.',
      );
    }
    return parseUsdPrices(res.body);
  }

  /// Pure parsing — bina network ke test hota hai.
  static Map<String, double> parseUsdPrices(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final out = <String, double>{};
    for (final entry in json.entries) {
      final data = entry.value;
      if (data is Map) {
        final usd = data['usd'];
        if (usd is num) out[entry.key] = usd.toDouble();
      }
    }
    return out;
  }

  /// CoinGecko rate: 1 From = kitna To (USD price se).
  static double rateFromUsdPrices(
    TokenInfo from,
    TokenInfo to,
    Map<String, double> prices,
  ) {
    final fromUsd = prices[from.coinGeckoId];
    final toUsd = prices[to.coinGeckoId];
    if (fromUsd == null || toUsd == null || toUsd == 0) {
      throw Exception('Rate not found for this pair (CoinGecko).');
    }
    return fromUsd / toUsd;
  }

  // ---------------------------------------------------------------------------
  // Quote — pehle SunSwap pool, nahi to CoinGecko estimate
  // ---------------------------------------------------------------------------

  /// Dono taraf Tron ke coins hon (USDT/TRX) to on-chain quote try karo.
  /// Pool na ho / quote fail ho to CoinGecko estimate par gir jao.
  /// Dono taraf ek hi EVM chain (Ethereum/BSC) ho to 1inch se quote —
  /// key set ho to live execute, nahi to CoinGecko quote-only.
  /// Cross-chain pair (jaise USDT-TRC20 -> ETH) hamesha quote-only hai.
  Future<SwapQuote> getQuote({
    required TokenInfo from,
    required TokenInfo to,
    required double amountIn,
  }) async {
    if (amountIn <= 0) throw Exception('The amount must be more than 0.');
    if (from.symbol == to.symbol) {
      throw Exception('Both sides have the same coin — there is no point in swapping.');
    }

    // EVM pair — 1inch (Tron pair nahi, isliye SunSwap check se pehle).
    final evmChainId = _evmChainIdForPair(from, to);
    if (evmChainId != null) {
      return _getEvmQuote(
        from: from,
        to: to,
        amountIn: amountIn,
        chainId: evmChainId,
      );
    }

    final isTronPair = from.isTronToken && to.isTronToken;
    if (!isTronPair || from.quoteOnly || to.quoteOnly) {
      // Cross-chain coin (ETH/SHIB/BTC) — sirf rate, execute nahi.
      final prices = await fetchUsdPrices();
      final rate = rateFromUsdPrices(from, to, prices);
      return SwapMath.buildQuote(
        from: from,
        to: to,
        amountIn: amountIn,
        rate: rate,
        rateSource: 'CoinGecko (estimate)',
        feePercent: SwapConfig.swapServiceFeePercent,
        slippagePercent: SwapConfig.swapSlippagePercent,
        mode: SwapMode.quoteOnly,
        quoteOnlyReason: to.quoteOnlyReason ?? from.quoteOnlyReason,
      );
    }

    // Tron pair (USDT <-> TRX): pehle pool se asli quote.
    final fee = SwapConfig.swapServiceFeePercent;
    final slippage = SwapConfig.swapSlippagePercent;
    try {
      final netIn = amountIn * (1 - fee);
      final out = await _routerQuote(from, to, netIn);
      if (out > 0) {
        final rate = out / netIn;
        return SwapMath.buildQuote(
          from: from,
          to: to,
          amountIn: amountIn,
          rate: rate,
          rateSource: 'SunSwap pool (on-chain)',
          feePercent: fee,
          slippagePercent: slippage,
          mode: SwapMode.liveTron,
        );
      }
    } catch (_) {
      // Pool quote nahi mila — neeche CoinGecko estimate par gir jao.
    }
    final prices = await fetchUsdPrices();
    final rate = rateFromUsdPrices(from, to, prices);
    return SwapMath.buildQuote(
      from: from,
      to: to,
      amountIn: amountIn,
      rate: rate,
      rateSource: 'CoinGecko (estimate — pool quote not available)',
      feePercent: fee,
      slippagePercent: slippage,
      mode: SwapMode.liveTron,
    );
  }

  /// EVM pair ka 1inch chain id — dono taraf ek hi chain ho to wahi,
  /// nahi to null (cross-chain / Tron pair).
  int? _evmChainIdForPair(TokenInfo from, TokenInfo to) {
    final a = _evmChainIdFor(from);
    final b = _evmChainIdFor(to);
    if (a == null || b == null || a != b) return null;
    return a;
  }

  /// Ek token kis EVM chain ka hai — curated id ya network string se.
  /// Tron/BTC tokens ke liye null.
  int? _evmChainIdFor(TokenInfo token) {
    switch (token.id) {
      case 'USDT-ERC20':
      case 'ETH':
      case 'SHIB':
        return OneInchConfig.ethereumChainId;
      case 'USDT-BEP20':
      case 'BNB':
        return OneInchConfig.bscChainId;
    }
    if (token.network.startsWith('Ethereum')) {
      return OneInchConfig.ethereumChainId;
    }
    if (token.network.startsWith('BNB Smart Chain')) {
      return OneInchConfig.bscChainId;
    }
    return null;
  }

  /// 1inch ke liye token address — native coin ke liye 0xeeee...,
  /// nahi to contract address (curated contracts config se).
  String _oneInchAddressFor(TokenInfo token) {
    if (token.isNative) return OneInchService.nativeTokenAddress;
    if (token.id == 'USDT-ERC20') return EthereumConfig.usdtErc20Contract;
    if (token.id == 'USDT-BEP20') return BscConfig.usdtBep20Contract;
    if (token.id == 'SHIB') return EthereumConfig.shibContract;
    return token.contractAddress ?? '';
  }

  /// EVM pair ka quote — PEHLE direct (bina API, bina key, bina limit),
  /// phir 1inch API fallback, nahi to CoinGecko estimate + quote-only.
  /// Direct: router contract ko seedha call (V2 + V3, jo zyada de wahi).
  /// Native coin (ETH/BNB) ho to direct skip — wo API se hota hai.
  Future<SwapQuote> _getEvmQuote({
    required TokenInfo from,
    required TokenInfo to,
    required double amountIn,
    required int chainId,
  }) async {
    final fee = SwapConfig.swapServiceFeePercent;
    final slippage = SwapConfig.swapSlippagePercent;
    final netIn = amountIn * (1 - fee);
    final netInSmallest = _toSmallest(netIn, from.decimals);

    // 1) Direct (bina API, bina key, bina limit) — pehle try karo.
    if (!from.isNative && !to.isNative) {
      try {
        final evm = chainId == OneInchConfig.ethereumChainId
            ? EvmService.ethereum()
            : EvmService.bsc();
        final direct = DirectSwapService(evm, chainId: chainId);
        final route = await direct.findRoute(
          src: _oneInchAddressFor(from),
          dst: _oneInchAddressFor(to),
          amountIn: netInSmallest,
        );
        final out = _fromSmallest(route.dstAmountSmallest, to.decimals);
        if (out > 0) {
          final rate = out / netIn;
          return SwapMath.buildQuote(
            from: from,
            to: to,
            amountIn: amountIn,
            rate: rate,
            rateSource: 'Direct (on-chain, no API) — ${route.label}',
            feePercent: fee,
            slippagePercent: slippage,
            mode: SwapMode.liveEvm,
            chainId: chainId,
            directDexHex: route.dexHex,
            directRoute: route.label,
          );
        }
      } catch (_) {
        // Direct na mile to neeche 1inch API fallback par gir jao.
      }
    }

    // 2) 1inch API (fallback) — key set ho to live execute, nahi to
    // CoinGecko estimate + quote-only (setup reason ke saath).
    if (!OneInchConfig.isConfigured) {
      final prices = await fetchUsdPrices();
      final rate = rateFromUsdPrices(from, to, prices);
      return SwapMath.buildQuote(
        from: from,
        to: to,
        amountIn: amountIn,
        rate: rate,
        rateSource: 'CoinGecko (estimate)',
        feePercent: fee,
        slippagePercent: slippage,
        mode: SwapMode.quoteOnly,
        quoteOnlyReason:
            'Swap execute ke liye 1inch API key chahiye — key set nahi '
            'hai, isliye sirf rate dikh raha hai. Free key: 1inch '
            'Developer Portal (portal.1inch.dev) se banao.',
      );
    }
    final quote = await _oneInch.getQuote(
      chainId: chainId,
      src: _oneInchAddressFor(from),
      dst: _oneInchAddressFor(to),
      amount: netInSmallest,
    );
    final out = _fromSmallest(quote.dstAmountSmallest, to.decimals);
    if (out <= 0) {
      throw Exception('1inch quote nahi mila — is pair par liquidity nahi hai.');
    }
    final rate = out / netIn;
    return SwapMath.buildQuote(
      from: from,
      to: to,
      amountIn: amountIn,
      rate: rate,
      rateSource: '1inch (on-chain)',
      feePercent: fee,
      slippagePercent: slippage,
      mode: SwapMode.liveEvm,
      chainId: chainId,
    );
  }

  /// SunSwap V2 router getAmountsOut — pool ka asli rate.
  /// Returns amountOut (To coin me). Pool na ho to throw karta hai.
  Future<double> _routerQuote(
    TokenInfo from,
    TokenInfo to,
    double netIn,
  ) async {
    final amountInSmallest = _toSmallest(netIn, from.decimals);
    final path = _swapPath(from, to);
    final parameter = AbiEncoder.encodeGetAmountsOut(amountInSmallest, path);
    final hex = await _triggerConstant(
      SwapConfig.sunSwapRouter,
      'getAmountsOut(uint256,address[])',
      parameter,
    );
    final amounts = CustomTokenService.decodeAbiUintArray(hex);
    if (amounts.length < 2) throw Exception('Pool quote not available.');
    final outSmallest = amounts.last;
    return _fromSmallest(outSmallest, to.decimals);
  }

  // ---------------------------------------------------------------------------
  // Execute — sirf USDT <-> TRX, Tron par, testnet pehle
  // ---------------------------------------------------------------------------

  /// Quote ko execute karta hai. Sirf liveTron/liveEvm mode me chalta
  /// hai — quote-only pair par call karo to Exception (UI Confirm ko
  /// disable rakhta hai, ye doosri line of defence hai).
  /// Returns txId + fee collection ki jaankari.
  /// [evmAddress] sirf liveEvm (1inch) swap ke liye chahiye (0x...).
  Future<SwapResult> executeSwap({
    required SwapQuote quote,
    required String fromAddress,
    String? evmAddress,
  }) async {
    if (!quote.isExecutable) {
      throw Exception(
        'This swap cannot be executed — ${quote.quoteOnlyReason ?? 'rate quote only'}.',
      );
    }
    if (quote.mode == SwapMode.liveEvm) {
      return _executeEvmSwap(quote: quote, evmAddress: evmAddress);
    }
    final from = quote.from;
    final to = quote.to;
    final netInSmallest = _toSmallest(quote.netAmountIn, from.decimals);
    final minOutSmallest = _toSmallest(quote.minOut, to.decimals);
    final deadline =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20 * 60;

    late final String txId;
    if (from.symbol == 'USDT' && to.symbol == 'TRX') {
      // 1) Router ko USDT spend karne ki permission (approve).
      final approveParam = AbiEncoder.encodeApprove(
        SwapConfig.sunSwapRouter,
        netInSmallest,
      );
      final approveTxId = await _api.callSmartContract(
        fromAddress: fromAddress,
        contractAddress: TronConfig.usdtContract,
        functionSelector: 'approve(address,uint256)',
        parameter: approveParam,
      );
      // Approve confirm hone ka wait karo — bina confirm hue swap fail hoga.
      await _waitForConfirmation(approveTxId);
      // 2) USDT -> TRX swap.
      final path = _swapPath(from, to);
      final param = AbiEncoder.encodeSwapExactTokensForTrx(
        netInSmallest,
        minOutSmallest,
        path,
        fromAddress,
        deadline,
      );
      txId = await _api.callSmartContract(
        fromAddress: fromAddress,
        contractAddress: SwapConfig.sunSwapRouter,
        functionSelector:
            'swapExactTokensForTRX(uint256,uint256,address[],address,uint256)',
        parameter: param,
      );
    } else if (from.symbol == 'TRX' && to.symbol == 'USDT') {
      // TRX -> USDT: TRX call_value ke saath jata hai, approve nahi chahiye.
      final path = _swapPath(from, to);
      final param = AbiEncoder.encodeSwapExactTrxForTokens(
        minOutSmallest,
        path,
        fromAddress,
        deadline,
      );
      txId = await _api.callSmartContract(
        fromAddress: fromAddress,
        contractAddress: SwapConfig.sunSwapRouter,
        functionSelector:
            'swapExactTRXForTokens(uint256,address[],address,uint256)',
        parameter: param,
        callValueSun: netInSmallest.toInt(),
      );
    } else {
      throw Exception(
        'On-chain swap for this pair is not in this starter (only USDT <-> TRX).',
      );
    }

    // Swap confirm hone ka wait karo, phir fee collect karo.
    await _waitForConfirmation(txId);
    final fee = await _collectFee(quote, fromAddress);
    return SwapResult(
      txId: txId,
      quote: quote,
      feeCollected: fee.collected,
      feeDestination: fee.destination,
      feeNote: fee.note,
    );
  }

  /// EVM swap execute — PEHLE direct (router contract, bina API),
  /// phir 1inch API fallback. Direct route (quote ke time chuna gaya)
  /// ho to wahi dex word use hota hai. Broadcast se pehle fail ho to
  /// API fallback par gir jate hain — swap broadcast hone ke baad
  /// fallback NAHI (double-swap se bachne ke liye).
  /// Private key sirf phone par sign karne ke liye use hoti hai.
  /// Fee: EVM swap par owner fee wallet (TRC20 address) me fee nahi
  /// bheji ja sakti — fee ka hissa user ke wallet me hi rehta hai
  /// (fee wallet set na hone jaisa hi, kabhi fake collection nahi).
  Future<SwapResult> _executeEvmSwap({
    required SwapQuote quote,
    required String? evmAddress,
  }) async {
    final chainId = quote.chainId;
    if (chainId == null) {
      throw Exception('Swap chain nahi mila.');
    }
    if (evmAddress == null || evmAddress.isEmpty) {
      throw Exception('EVM address nahi mila.');
    }
    // Direct route ho to pehle direct se try karo. Sirf broadcast se
    // pehle wale steps (_prepareDirectSwap) try/catch me hain — swap
    // broadcast hone ke baad fallback nahi hota.
    if (quote.directDexHex != null) {
      ({EvmService evm, OneInchTx swapTx, String privateKey})? prepared;
      try {
        prepared =
            await _prepareDirectSwap(quote: quote, evmAddress: evmAddress);
      } catch (_) {
        prepared = null; // Pre-broadcast failure -> API fallback.
      }
      if (prepared != null) {
        final txHash = await prepared.evm.sendRawTransaction(
          fromAddress: evmAddress,
          to: prepared.swapTx.to,
          data: prepared.swapTx.dataBytes,
          valueWei: prepared.swapTx.valueWei,
          privateKeyHex: prepared.privateKey,
          gasLimit: prepared.swapTx.gasLimit,
        );
        await _waitForEvmConfirmation(prepared.evm, txHash);
        return SwapResult(
          txId: txHash,
          quote: quote,
          feeCollected: false,
          feeDestination: null,
          feeNote:
              'EVM swap par fee owner ke TRC20 fee wallet me nahi bheji ja '
              'sakti — fee ka hissa tumhare wallet me hi rehta hai.',
        );
      }
    }
    return _executeEvmSwapApi(quote: quote, evmAddress: evmAddress);
  }

  /// Direct swap ke broadcast-se-pehle wale steps: allowance (eth_call,
  /// bina API), approve (agar chahiye, local calldata), swap tx banao
  /// (local unoswap calldata). Koi bhi step fail ho to throw karta hai
  /// (caller API fallback par gir jata hai — abhi tak swap broadcast
  /// nahi hua, isliye safe; approve broadcast hua ho to bhi safe hai,
  /// wo sirf router ko permission hai).
  /// Returns (evm, swapTx, privateKey) — broadcast caller karta hai.
  Future<({EvmService evm, OneInchTx swapTx, String privateKey})>
      _prepareDirectSwap({
    required SwapQuote quote,
    required String evmAddress,
  }) async {
    final chainId = quote.chainId!;
    final evm = chainId == OneInchConfig.ethereumChainId
        ? EvmService.ethereum()
        : EvmService.bsc();
    final direct = DirectSwapService(evm, chainId: chainId);
    final privateKey = await WalletService().getEthereumPrivateKeyHex();
    final from = quote.from;
    final netInSmallest = _toSmallest(quote.netAmountIn, from.decimals);
    final tokenAddress = _oneInchAddressFor(from);
    // 1) Approve (token ke liye — direct quote sirf token->token ke
    //    liye banta hai, isliye from hamesha token hai).
    final allowance = await direct.getAllowance(
      token: tokenAddress,
      owner: evmAddress,
    );
    if (allowance < netInSmallest) {
      final approveTx = direct.buildApproveTx(
        token: tokenAddress,
        amount: netInSmallest,
      );
      final approveHash = await evm.sendRawTransaction(
        fromAddress: evmAddress,
        to: approveTx.to,
        data: approveTx.dataBytes,
        valueWei: BigInt.zero,
        privateKeyHex: privateKey,
        gasLimit: approveTx.gasLimit,
      );
      await _waitForEvmConfirmation(evm, approveHash);
    }
    // 2) Swap tx banao (local unoswap calldata, quote wala dex word).
    final minOutSmallest = _toSmallest(quote.minOut, quote.to.decimals);
    final swapTx = direct.buildSwapTx(
      token: tokenAddress,
      amount: netInSmallest,
      minReturn: minOutSmallest,
      dexHex: quote.directDexHex!,
    );
    return (evm: evm, swapTx: swapTx, privateKey: privateKey);
  }

  /// 1inch API swap execute (Ethereum/BSC) — allowance -> approve ->
  /// swap. Direct fail ho to fallback, ya direct route na ho to yehi
  /// chalta hai. Private key sirf phone par sign karne ke liye use hoti
  /// hai. Fee: EVM swap par owner fee wallet (TRC20 address) me fee
  /// nahi bheji ja sakti — fee ka hissa user ke wallet me hi rehta hai
  /// (fee wallet set na hone jaisa hi, kabhi fake collection nahi).
  Future<SwapResult> _executeEvmSwapApi({
    required SwapQuote quote,
    required String? evmAddress,
  }) async {
    final chainId = quote.chainId;
    if (chainId == null) {
      throw Exception('Swap chain nahi mila.');
    }
    if (evmAddress == null || evmAddress.isEmpty) {
      throw Exception('EVM address nahi mila.');
    }
    final evm = chainId == OneInchConfig.ethereumChainId
        ? EvmService.ethereum()
        : EvmService.bsc();
    final privateKey = await WalletService().getEthereumPrivateKeyHex();
    final from = quote.from;
    final netInSmallest = _toSmallest(quote.netAmountIn, from.decimals);
    final deadline =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20 * 60;

    // 1) Approve (sirf token ke liye — native ETH/BNB ko nahi chahiye).
    if (!from.isNative) {
      final tokenAddress = _oneInchAddressFor(from);
      final allowance = await _oneInch.getAllowance(
        chainId: chainId,
        tokenAddress: tokenAddress,
        walletAddress: evmAddress,
      );
      if (allowance < netInSmallest) {
        final approveTx = await _oneInch.getApproveTx(
          chainId: chainId,
          tokenAddress: tokenAddress,
          amount: netInSmallest,
        );
        final approveHash = await evm.sendRawTransaction(
          fromAddress: evmAddress,
          to: approveTx.to,
          data: approveTx.dataBytes,
          valueWei: BigInt.zero,
          privateKeyHex: privateKey,
          gasLimit: approveTx.gasLimit,
        );
        await _waitForEvmConfirmation(evm, approveHash);
      }
    }

    // 2) Swap tx (1inch calldata) — sign + broadcast.
    final swap = await _oneInch.getSwapTx(
      chainId: chainId,
      src: _oneInchAddressFor(from),
      dst: _oneInchAddressFor(quote.to),
      amount: netInSmallest,
      from: evmAddress,
      slippage: SwapConfig.swapSlippagePercent * 100,
      deadline: deadline,
    );
    final txHash = await evm.sendRawTransaction(
      fromAddress: evmAddress,
      to: swap.tx.to,
      data: swap.tx.dataBytes,
      valueWei: swap.tx.valueWei,
      privateKeyHex: privateKey,
      gasLimit: swap.tx.gasLimit,
    );
    await _waitForEvmConfirmation(evm, txHash);
    return SwapResult(
      txId: txHash,
      quote: quote,
      feeCollected: false,
      feeDestination: null,
      feeNote:
          'EVM swap par fee owner ke TRC20 fee wallet me nahi bheji ja '
          'sakti — fee ka hissa tumhare wallet me hi rehta hai.',
    );
  }

  /// EVM tx confirm hone ka wait — zyada se zyada ~60 second.
  Future<void> _waitForEvmConfirmation(EvmService evm, String txHash) async {
    for (var i = 0; i < 6; i++) {
      await Future.delayed(const Duration(seconds: 10));
      final status = await evm.getTxStatus(txHash);
      if (status == 'confirmed') return;
      if (status == 'failed') {
        throw Exception('The transaction failed (tx: $txHash).');
      }
    }
    // Timeout: transaction abhi bhi Pending ho sakti hai — caller
    // History me status dekh sakta hai. Yahan throw nahi karte taaki
    // swap ka txId user ko mil jaye.
  }

  /// Service fee owner ke fee wallet ko bhejta hai (agar set hai).
  /// Fee USI COIN me bhejti hai jo swap hua tha — USDT swap hua to
  /// USDT me, TRX swap hua to TRX me. Alag coin (BNB ya koi aur) me
  /// fee kabhi nahi lagti, user ko fee ke liye alag coin nahi chahiye.
  /// Fee wallet set nahi hai to kuch nahi karta — fee ka hissa user ke
  /// wallet me hi rehta hai (kyunki sirf net amount swap hua tha).
  /// Fee transfer fail ho to swap ko fail nahi karta — note me likhta hai.
  Future<({bool collected, String? destination, String? note})>
      _collectFee(SwapQuote quote, String fromAddress) async {
    final feeWallet = SwapConfig.ownerFeeWalletAddress;
    if (feeWallet.isEmpty) {
      return (
        collected: false,
        destination: null,
        note: 'The fee wallet is not set — the fee was not collected, and the fee amount '
            'stayed in your wallet. To receive the fee, add your '
            'TRC20 address in the config.',
      );
    }
    if (quote.serviceFee <= 0) {
      return (collected: false, destination: null, note: 'The fee is 0.');
    }
    try {
      if (quote.from.symbol == 'USDT') {
        await _api.sendUsdt(
          fromAddress: fromAddress,
          toAddress: feeWallet,
          amountUsdt: quote.serviceFee,
        );
      } else {
        await _api.sendTrx(
          fromAddress: fromAddress,
          toAddress: feeWallet,
          amountTrx: quote.serviceFee,
        );
      }
      return (collected: true, destination: feeWallet, note: null);
    } catch (e) {
      return (
        collected: false,
        destination: null,
        note: 'Fee transfer failed ($e) — the swap is done, and the fee '
            'stayed in your wallet.',
      );
    }
  }

  Future<void> _waitForConfirmation(String txId) async {
    // Zyada se zyada ~60 second wait karo (10 sec x 6 try).
    for (var i = 0; i < 6; i++) {
      await Future.delayed(const Duration(seconds: 10));
      final status = await _api.getTransactionStatus(txId);
      if (status == TxStatus.confirmed) return;
      if (status == TxStatus.failed) {
        throw Exception('The transaction failed (tx: $txId).');
      }
    }
    // Timeout: transaction abhi bhi Pending ho sakti hai — caller
    // History me status dekh sakta hai. Yahan throw nahi karte taaki
    // swap ka txId user ko mil jaye.
  }

  // ---------------------------------------------------------------------------
  // Swap path + amounts
  // ---------------------------------------------------------------------------

  /// Router ke liye token path: USDT->TRX = [USDT, WTRX],
  /// TRX->USDT = [WTRX, USDT]. TRX hamesha WTRX ke roop me jata hai.
  /// Id se pehchante hain (symbol se nahi) — USDT TRC20 aur USDT BEP20
  /// ka symbol ek hai, id alag hai. BEP20 pair yahan kabhi nahi aata
  /// (wo quote-only hai, execute nahi hota).
  List<String> _swapPath(TokenInfo from, TokenInfo to) {
    String addr(TokenInfo t) {
      if (t.symbol == 'TRX') return SwapConfig.wtrxContract;
      if (t.id == 'USDT-TRC20') return TronConfig.usdtContract;
      return usdtContractFor(t);
    }

    return [addr(from), addr(to)];
  }

  BigInt _toSmallest(double amount, int decimals) {
    var scaled = amount;
    for (var i = 0; i < decimals; i++) {
      scaled *= 10;
    }
    return BigInt.from(scaled.round());
  }

  double _fromSmallest(BigInt smallest, int decimals) {
    var divisor = 1.0;
    for (var i = 0; i < decimals; i++) {
      divisor *= 10;
    }
    return smallest.toDouble() / divisor;
  }

  Map<String, String> get _triggerHeaders {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (TronConfig.tronGridApiKey.isNotEmpty) {
      headers['TRON-PRO-API-KEY'] = TronConfig.tronGridApiKey;
    }
    return headers;
  }

  Future<String> _triggerConstant(
    String contract,
    String functionSelector,
    String parameter,
  ) async {
    final res = await tronGridRequest(
      TronConfig.baseUrls,
      (base) => _client.post(
        Uri.parse('$base/wallet/triggerconstantcontract'),
        headers: _triggerHeaders,
        body: jsonEncode({
          'owner_address': 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb',
          'contract_address': contract,
          'function_selector': functionSelector,
          'parameter': parameter,
          'visible': true,
        }),
      ),
    );
    if (res.statusCode != 200) {
      throw Exception('Could not fetch the quote (HTTP ${res.statusCode}).');
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final result = json['result'];
    if (result is Map && result['result'] != true) {
      throw Exception('Pool quote failed: ${json['Error'] ?? 'unknown'}.');
    }
    final constantResult = json['constant_result'];
    if (constantResult is! List || constantResult.isEmpty) return '';
    return constantResult.first.toString();
  }
}

// ---------------------------------------------------------------------------
// ABI encoding — SunSwap V2 router calls ke liye (pure, testable)
// ---------------------------------------------------------------------------

/// Ethereum/Tron ABI encoding ke chhote helpers.
/// Selector = Keccak-256(signature) ke pehle 4 bytes.
/// Address = 20 bytes (Tron hex '41...' se aakhri 20 bytes).
/// uint256 = 32 bytes big-endian. Dynamic array = offset + length + items.
class AbiEncoder {
  static String functionSelector(String signature) {
    final digest = KeccakDigest(256);
    final input = Uint8List.fromList(signature.codeUnits);
    digest.update(input, 0, input.length);
    final out = Uint8List(32);
    digest.doFinal(out, 0);
    return _bytesToHex(out.sublist(0, 4));
  }

  static String encodeUint256(BigInt value) {
    return value.toRadixString(16).padLeft(64, '0');
  }

  /// Tron address (T... ya 41... hex) -> 32-byte padded ABI address.
  static String encodeAddress(String tronAddress) {
    final hex = tronAddress.startsWith('T')
        ? WalletService.tronAddressToHex(tronAddress)
        : tronAddress.replaceFirst('0x', '');
    // '41' + 20 bytes -> aakhri 40 hex chars = 20 bytes.
    final addressBytes = hex.substring(hex.length - 40);
    return addressBytes.padLeft(64, '0');
  }

  /// address[] dynamic array: offset + length + har address (32 byte slot).
  /// [offset] = array shuru hone tak ke bytes (head se).
  static String encodeAddressArray(List<String> addresses, int offset) {
    final buffer = StringBuffer();
    buffer.write(offset.toRadixString(16).padLeft(64, '0'));
    buffer.write(addresses.length.toRadixString(16).padLeft(64, '0'));
    for (final a in addresses) {
      buffer.write(encodeAddress(a));
    }
    return buffer.toString();
  }

  /// getAmountsOut(uint256 amountIn, address[] path) — quote ke liye.
  static String encodeGetAmountsOut(
    BigInt amountIn,
    List<String> path,
  ) {
    // Head: amountIn (32) + offset (32) = 64 bytes, phir array.
    return encodeUint256(amountIn) + encodeAddressArray(path, 64);
  }

  /// approve(address spender, uint256 amount).
  static String encodeApprove(String spender, BigInt amount) {
    return encodeAddress(spender) + encodeUint256(amount);
  }

  /// swapExactTokensForTRX(amountIn, amountOutMin, path, to, deadline).
  /// Head 5 slots = 160 bytes: amountIn, amountOutMin, offset(160),
  /// to, deadline — phir tail me path array (length + items).
  static String encodeSwapExactTokensForTrx(
    BigInt amountIn,
    BigInt amountOutMin,
    List<String> path,
    String to,
    int deadline,
  ) {
    final head = encodeUint256(amountIn) +
        encodeUint256(amountOutMin) +
        encodeUint256(BigInt.from(160)) +
        encodeAddress(to) +
        encodeUint256(BigInt.from(deadline));
    return head + _addressArrayTail(path);
  }

  /// swapExactTRXForTokens(amountOutMin, path, to, deadline).
  /// Head 4 slots = 128 bytes: amountOutMin, offset(128), to,
  /// deadline — phir tail me path array (length + items).
  static String encodeSwapExactTrxForTokens(
    BigInt amountOutMin,
    List<String> path,
    String to,
    int deadline,
  ) {
    final head = encodeUint256(amountOutMin) +
        encodeUint256(BigInt.from(128)) +
        encodeAddress(to) +
        encodeUint256(BigInt.from(deadline));
    return head + _addressArrayTail(path);
  }

  /// Dynamic array ka tail: length + har address (offset head me hota hai).
  static String _addressArrayTail(List<String> addresses) {
    final buffer = StringBuffer();
    buffer.write(addresses.length.toRadixString(16).padLeft(64, '0'));
    for (final a in addresses) {
      buffer.write(encodeAddress(a));
    }
    return buffer.toString();
  }

  static String _bytesToHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
