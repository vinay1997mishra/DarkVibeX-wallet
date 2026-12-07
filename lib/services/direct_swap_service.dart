// Direct swap — 1inch Aggregation Router V6 ko SEEDHA call karta hai,
// bina 1inch Swap API (HTTP) ke, isliye bina API key, bina rate limit.
//
// Mr. Wrong ka order (2026-12-08): "Direct contract calls kar do, bina
// limit ke" — 1inch free plan ki limit sirf 5 hai, isliye API ki jagah
// router contract ko seedha call karte hain.
//
// KAISE KAAM KARTA HAI (sab kuch verify kiya hua, live on-chain):
//   Router V6: 0x111111125421cA6dc452d289314280a0f8842A65 — Ethereum +
//   BSC dono par same address (CREATE2), code dono par verify kiya.
//   Source: Etherscan/Blockscout verified (AggregationRouterV6).
//   - unoswap(token, amount, minReturn, dex) — selector 0x83800a8e.
//     `dex` ek 256-bit word hai (ProtocolLib + UnoswapRouter source se):
//       bits 0-159:   pool address
//       bits 160-191: numerator — V2 fee (997000000 = Uniswap 0.3%,
//                       997500000 = PancakeSwap 0.25%; 0 = default 997M)
//       bit 247:      zeroForOne (src == pool.token0 ho to 1)
//       bit 251:      WETH_NOT_WRAP (token->token swap me 1)
//       bit 252:      WETH_UNWRAP (native ETH lene par 1 — abhi use nahi)
//       bits 253-255: protocol (0 = Uniswap V2, 1 = Uniswap V3,
//                       2 = Curve — Curve abhi support nahi)
//   - Quote V2: pool ke getReserves() se — router ka formula hi hai:
//       out = amount * num * reserve1 / (amount * num + reserve0 * 1e9)
//     (reserves zeroForOne ke hisab se order hote hain). Live verify:
//     100 USDC -> 68425499329760678 wei WETH (Uniswap V2 pair).
//   - Quote V3: V3 Quoter se eth_call (koi approval nahi chahiye):
//       ETH: Uniswap V1 Quoter, quoteExactInputSingle (0xf7729d43)
//       BSC: PancakeSwap QuoterV2, struct wali (0xc6a5026a)
//     Live verify: 100 USDC -> 68430965527651578 wei WETH (V3, ETH).
//   - Allowance/approve: router ko approve karte hain (exact amount,
//     infinite nahi) — eth_call allowance() + approve calldata, bina API.
//   - Swap execute: unoswap calldata ko EvmService.sendRawTransaction
//     se sign + broadcast karte hain (wahi pattern jo 1inch API wala
//     swap use karta hai).
//
// SCOPE (v1 — imaandaari se):
//   - Sirf token -> token (ERC20/BEP20 dono taraf). Native ETH/BNB
//     (0xeeee...) direct me nahi — wo 1inch API fallback se hota hai.
//   - V2 + V3 dono try karte hain, jo zyada de wo route chunta hai.
//     Koi pool na mile to throw karta hai — caller API fallback par
//     gir jata hai (SwapService dekho).
//   - Curve pools support nahi (alag encoding, coin indices chahiye).
//   - Tron SunSwap V2 waise hi rahega (wo pehle se direct hai).
//
// SAFETY:
//   - Quote sirf eth_call / reserves se hai — koi paise nahi hilte.
//   - Execute me minReturn (slippage ke saath) router ko dete hain —
//     kam mile to transaction revert hoti hai, paise nahi jate (sirf
//     gas jalti hai, wo bhi sirf broadcast hone par).
//   - Approve hamesha EXACT amount ka hota hai, infinite kabhi nahi.

import '../config.dart';
import 'evm_service.dart';
import 'oneinch_service.dart';

/// Direct route — quote ke time jo pool/dex chuna gaya, execute usi ko
/// use karta hai (dobara dhoondhne par route badal sakta hai).
class DirectRoute {
  /// 'Uniswap V2' / 'Uniswap V3' / 'PancakeSwap V2' / 'PancakeSwap V3'.
  final String label;

  /// Pool address (0x...).
  final String pool;

  /// 256-bit dex word (unoswap ka 4th param) — hex string (0x...).
  final String dexHex;

  /// Milne wala amount (destination token ki smallest units me).
  final BigInt dstAmountSmallest;

  const DirectRoute({
    required this.label,
    required this.pool,
    required this.dexHex,
    required this.dstAmountSmallest,
  });
}

class DirectSwapService {
  /// Chain ka EVM service (RPC + signing ke liye) — SwapService deta hai.
  final EvmService evm;

  /// Chain id (1 = Ethereum, 56 = BSC).
  final int chainId;

  DirectSwapService(this.evm, {required this.chainId});

  /// 1inch Aggregation Router V6 — dono chains par same address.
  static const String routerAddress = DirectSwapConfig.routerV6;

  // ---------------------------------------------------------------------------
  // Pure builders — bina network ke test hote hain
  // ---------------------------------------------------------------------------

  /// V2 pool ke liye dex word banao.
  /// [numerator]: fee factor (997000000 = 0.3%, 997500000 = 0.25%).
  /// [zeroForOne]: src == pool.token0 ho to true.
  static BigInt buildDexV2({
    required String pool,
    required int numerator,
    required bool zeroForOne,
  }) {
    var dex = _addressToBigInt(pool);
    dex |= BigInt.from(numerator) << 160;
    if (zeroForOne) dex |= BigInt.one << 247;
    dex |= BigInt.one << 251; // WETH_NOT_WRAP (token -> token).
    // Protocol bits 253-255 = 0 (UniswapV2).
    return dex;
  }

  /// V3 pool ke liye dex word banao.
  static BigInt buildDexV3({
    required String pool,
    required bool zeroForOne,
  }) {
    var dex = _addressToBigInt(pool);
    if (zeroForOne) dex |= BigInt.one << 247;
    dex |= BigInt.one << 251; // WETH_NOT_WRAP (token -> token).
    dex |= BigInt.one << 253; // Protocol = 1 (UniswapV3).
    return dex;
  }

  /// unoswap(token, amount, minReturn, dex) calldata (0x... hex).
  /// Selector 0x83800a8e — V6 source + real on-chain txs se verify kiya.
  static String encodeUnoswap({
    required String token,
    required BigInt amount,
    required BigInt minReturn,
    required BigInt dex,
  }) {
    return '0x83800a8e' +
        _abiAddress(token) +
        _abiUint256(amount) +
        _abiUint256(minReturn) +
        _abiUint256(dex);
  }

  /// approve(spender, amount) calldata (0x... hex) — selector 0x095ea7b3.
  static String encodeApprove({
    required String spender,
    required BigInt amount,
  }) {
    return '0x095ea7b3' + _abiAddress(spender) + _abiUint256(amount);
  }

  /// allowance(owner, spender) eth_call data (0x... hex) — 0xdd62ed3e.
  static String encodeAllowance({
    required String owner,
    required String spender,
  }) {
    return '0xdd62ed3e' + _abiAddress(owner) + _abiAddress(spender);
  }

  /// getPair(tokenA, tokenB) eth_call data — 0xe6a43905.
  static String encodeGetPair(String tokenA, String tokenB) {
    return '0xe6a43905' + _abiAddress(tokenA) + _abiAddress(tokenB);
  }

  /// getPool(tokenA, tokenB, fee) eth_call data — 0x1698ee82.
  static String encodeGetPool(String tokenA, String tokenB, int fee) {
    return '0x1698ee82' +
        _abiAddress(tokenA) +
        _abiAddress(tokenB) +
        _abiUint256(BigInt.from(fee));
  }

  /// V3 quote: ETH par V1 Quoter (5 args), BSC par QuoterV2 (struct).
  static String encodeV3Quote({
    required int chainId,
    required String tokenIn,
    required String tokenOut,
    required int fee,
    required BigInt amountIn,
  }) {
    if (chainId == OneInchConfig.ethereumChainId) {
      // Uniswap V1 Quoter: quoteExactInputSingle(address,address,
      // uint24,uint256,uint160) — selector 0xf7729d43.
      return '0xf7729d43' +
          _abiAddress(tokenIn) +
          _abiAddress(tokenOut) +
          _abiUint256(BigInt.from(fee)) +
          _abiUint256(amountIn) +
          _abiUint256(BigInt.zero);
    }
    // PancakeSwap QuoterV2: quoteExactInputSingle((address,address,
    // uint256,uint24,uint160)) — selector 0xc6a5026a, struct = 5 words.
    return '0xc6a5026a' +
        _abiAddress(tokenIn) +
        _abiAddress(tokenOut) +
        _abiUint256(amountIn) +
        _abiUint256(BigInt.from(fee)) +
        _abiUint256(BigInt.zero);
  }

  /// V2 quote — router ka formula (reserves se, bina network ke).
  /// [reserve0]/[reserve1]: pool ke reserves (token0/token1 ke hisab se).
  /// [zeroForOne]: src == token0 ho to true (reserves usi hisab se
  /// order hote hain: zeroForOne ho to reserve0 = src reserve).
  static BigInt v2QuoteFromReserves({
    required BigInt amountIn,
    required BigInt reserve0,
    required BigInt reserve1,
    required bool zeroForOne,
    required int numerator,
  }) {
    final reserveIn = zeroForOne ? reserve0 : reserve1;
    final reserveOut = zeroForOne ? reserve1 : reserve0;
    final numeratorBig = BigInt.from(numerator);
    const denominator = 1000000000; // 1e9 — router ka _DENOMINATOR.
    final scaledIn = amountIn * numeratorBig;
    return (scaledIn * reserveOut) ~/
        (scaledIn + reserveIn * BigInt.from(denominator));
  }

  /// eth_call result (0x hex) ka pehla 32-byte word -> BigInt.
  /// Khaali / chhota result ho to throw karta hai.
  static BigInt parseUint256(String hexResult) {
    final clean =
        hexResult.startsWith('0x') ? hexResult.substring(2) : hexResult;
    if (clean.length < 64) {
      throw Exception('Contract call ka result adhura hai.');
    }
    return BigInt.parse(clean.substring(0, 64), radix: 16);
  }

  /// eth_call result ka pehla word -> address (0x... lowercase).
  /// Zero address (koi pool nahi) bhi waise hi aata hai.
  static String parseAddress(String hexResult) {
    final clean =
        hexResult.startsWith('0x') ? hexResult.substring(2) : hexResult;
    if (clean.length < 64) {
      throw Exception('Contract call ka result adhura hai.');
    }
    return '0x${clean.substring(24, 64)}'.toLowerCase();
  }

  /// getReserves() result (3 words) -> (reserve0, reserve1).
  static (BigInt reserve0, BigInt reserve1) parseReserves(
    String hexResult,
  ) {
    final clean =
        hexResult.startsWith('0x') ? hexResult.substring(2) : hexResult;
    if (clean.length < 128) {
      throw Exception('getReserves ka result adhura hai.');
    }
    return (
      BigInt.parse(clean.substring(0, 64), radix: 16),
      BigInt.parse(clean.substring(64, 128), radix: 16),
    );
  }

  /// Slippage ke saath minReturn: amountOut * (1 - slippageFraction).
  /// [slippageFraction]: 0.01 = 1%.
  static BigInt minReturnFor(BigInt amountOut, double slippageFraction) {
    final keep = BigInt.from(((1 - slippageFraction) * 10000).round());
    return amountOut * keep ~/ BigInt.from(10000);
  }

  // ---------------------------------------------------------------------------
  // Route discovery — eth_call se (koi API key nahi, koi rate limit nahi)
  // ---------------------------------------------------------------------------

  /// Is pair ke liye sabse achha direct route dhoondho (V2 + V3, jo
  /// zyada de wahi). Koi pool na mile to throw karta hai (caller API
  /// fallback par gir jata hai). Native token (0xeeee...) ho to bhi
  /// throw karta hai — wo API fallback se hota hai.
  Future<DirectRoute> findRoute({
    required String src,
    required String dst,
    required BigInt amountIn,
  }) async {
    if (_isNative(src) || _isNative(dst)) {
      throw Exception(
        'Direct swap sirf token -> token hai — native coin API se hota hai.',
      );
    }
    DirectRoute? best;
    // V2 pehle (har pair par hota hai, sasta quote).
    try {
      final v2 = await _v2Route(src: src, dst: dst, amountIn: amountIn);
      if (v2 != null) best = v2;
    } catch (_) {
      // V2 na mile to V3 try karo.
    }
    // V3 (har fee tier, jo zyada de wahi).
    try {
      final v3 = await _v3Route(src: src, dst: dst, amountIn: amountIn);
      if (v3 != null) {
        if (best == null ||
            v3.dstAmountSmallest > best.dstAmountSmallest) {
          best = v3;
        }
      }
    } catch (_) {
      // V3 na mile to V2 hi rahega.
    }
    if (best == null || best.dstAmountSmallest <= BigInt.zero) {
      throw Exception(
        'Direct swap ke liye is pair par koi pool nahi mila.',
      );
    }
    return best;
  }

  /// V2 route: factory getPair -> token0 -> getReserves -> formula.
  Future<DirectRoute?> _v2Route({
    required String src,
    required String dst,
    required BigInt amountIn,
  }) async {
    final factory = chainId == OneInchConfig.ethereumChainId
        ? DirectSwapConfig.uniswapV2Factory
        : DirectSwapConfig.pancakeV2Factory;
    final numerator = chainId == OneInchConfig.ethereumChainId
        ? DirectSwapConfig.uniswapV2Numerator
        : DirectSwapConfig.pancakeV2Numerator;
    final label = chainId == OneInchConfig.ethereumChainId
        ? 'Uniswap V2'
        : 'PancakeSwap V2';
    final pairHex = await evm.callContract(
      to: factory,
      data: encodeGetPair(src, dst),
    );
    final pool = parseAddress(pairHex);
    if (_isZeroAddress(pool)) return null;
    final token0Hex = await evm.callContract(
      to: pool,
      data: '0x0dfe1681', // token0()
    );
    final token0 = parseAddress(token0Hex);
    final zeroForOne = src.toLowerCase() == token0;
    final reservesHex = await evm.callContract(
      to: pool,
      data: '0x0902f1ac', // getReserves()
    );
    final (reserve0, reserve1) = parseReserves(reservesHex);
    if (reserve0 <= BigInt.zero || reserve1 <= BigInt.zero) return null;
    final out = v2QuoteFromReserves(
      amountIn: amountIn,
      reserve0: reserve0,
      reserve1: reserve1,
      zeroForOne: zeroForOne,
      numerator: numerator,
    );
    if (out <= BigInt.zero) return null;
    final dex = buildDexV2(
      pool: pool,
      numerator: numerator,
      zeroForOne: zeroForOne,
    );
    return DirectRoute(
      label: label,
      pool: pool,
      dexHex: '0x${dex.toRadixString(16).padLeft(64, '0')}',
      dstAmountSmallest: out,
    );
  }

  /// V3 route: har fee tier par factory getPool -> token0 -> quoter.
  /// Jo tier zyada de wahi route. Koi pool na mile to null.
  Future<DirectRoute?> _v3Route({
    required String src,
    required String dst,
    required BigInt amountIn,
  }) async {
    final factory = chainId == OneInchConfig.ethereumChainId
        ? DirectSwapConfig.uniswapV3Factory
        : DirectSwapConfig.pancakeV3Factory;
    final quoter = chainId == OneInchConfig.ethereumChainId
        ? DirectSwapConfig.uniswapQuoter
        : DirectSwapConfig.pancakeQuoterV2;
    final fees = chainId == OneInchConfig.ethereumChainId
        ? DirectSwapConfig.uniswapV3Fees
        : DirectSwapConfig.pancakeV3Fees;
    final label = chainId == OneInchConfig.ethereumChainId
        ? 'Uniswap V3'
        : 'PancakeSwap V3';
    DirectRoute? best;
    for (final fee in fees) {
      try {
        final poolHex = await evm.callContract(
          to: factory,
          data: encodeGetPool(src, dst, fee),
        );
        final pool = parseAddress(poolHex);
        if (_isZeroAddress(pool)) continue;
        final token0Hex = await evm.callContract(
          to: pool,
          data: '0x0dfe1681', // token0()
        );
        final token0 = parseAddress(token0Hex);
        final zeroForOne = src.toLowerCase() == token0;
        final quoteHex = await evm.callContract(
          to: quoter,
          data: encodeV3Quote(
            chainId: chainId,
            tokenIn: src,
            tokenOut: dst,
            fee: fee,
            amountIn: amountIn,
          ),
        );
        final out = parseUint256(quoteHex);
        if (out <= BigInt.zero) continue;
        if (best != null && out <= best.dstAmountSmallest) continue;
        final dex = buildDexV3(pool: pool, zeroForOne: zeroForOne);
        best = DirectRoute(
          label: label,
          pool: pool,
          dexHex: '0x${dex.toRadixString(16).padLeft(64, '0')}',
          dstAmountSmallest: out,
        );
      } catch (_) {
        // Is fee tier par pool/quote na mile to agla tier try karo.
        continue;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------------------
  // Allowance / approve / swap tx — bina API ke
  // ---------------------------------------------------------------------------

  /// Router ko kitna spend karne ki permission hai (eth_call, bina API).
  Future<BigInt> getAllowance({
    required String token,
    required String owner,
  }) async {
    final hex = await evm.callContract(
      to: token,
      data: encodeAllowance(owner: owner, spender: routerAddress),
    );
    return parseUint256(hex);
  }

  /// Approve tx (local calldata, bina API) — router ko EXACT amount ki
  /// permission. To = token contract, value = 0.
  OneInchTx buildApproveTx({
    required String token,
    required BigInt amount,
  }) {
    return OneInchTx(
      to: token,
      data: encodeApprove(spender: routerAddress, amount: amount),
      valueWei: BigInt.zero,
    );
  }

  /// Swap tx (local calldata, bina API) — unoswap ko router par bhejo.
  /// [dexHex]: quote ke time ka dex word (route se). [minReturn]:
  /// slippage ke saath minimum (kam mile to tx revert hoti hai).
  OneInchTx buildSwapTx({
    required String token,
    required BigInt amount,
    required BigInt minReturn,
    required String dexHex,
  }) {
    final dex = BigInt.parse(
      dexHex.startsWith('0x') ? dexHex.substring(2) : dexHex,
      radix: 16,
    );
    return OneInchTx(
      to: routerAddress,
      data: encodeUnoswap(
        token: token,
        amount: amount,
        minReturn: minReturn,
        dex: dex,
      ),
      valueWei: BigInt.zero,
    );
  }

  // ---------------------------------------------------------------------------
  // Small helpers
  // ---------------------------------------------------------------------------

  static bool _isNative(String address) =>
      address.toLowerCase() == OneInchService.nativeTokenAddress;

  static bool _isZeroAddress(String address) =>
      BigInt.parse(
            address.startsWith('0x') ? address.substring(2) : address,
            radix: 16,
          ) ==
          BigInt.zero;

  static BigInt _addressToBigInt(String address) {
    final clean = address.startsWith('0x')
        ? address.substring(2)
        : address;
    return BigInt.parse(clean, radix: 16);
  }

  /// ABI address: 0x address ko 32-byte slot me (24 zero + 20 bytes).
  static String _abiAddress(String address) {
    final clean = address.toLowerCase().replaceFirst('0x', '');
    return clean.padLeft(64, '0');
  }

  /// ABI uint256: 32-byte big-endian hex (0x nahi).
  static String _abiUint256(BigInt value) {
    return value.toRadixString(16).padLeft(64, '0');
  }
}
