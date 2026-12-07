// Tests: Direct swap (1inch Router V6, bina API) — pure builders/parsers.
//
// Koi network call nahi — sab pure maths/encoding hain, isliye ye tests
// bina internet aur bina API key ke chalte hain.
//
// Expected values LIVE on-chain se verify kiye hue hain (2026-12-08,
// eth_call / real txs se):
//   - dex words: asli 1inch unoswap txs ke dex word se bit-for-bit match
//     (tx1 V2 zeroForOne=0, tx3 V2 zeroForOne=1, tx2 V3 zeroForOne=1).
//   - V2 quote: Uniswap V2 USDC/WETH pair ke live reserves se
//     (100 USDC -> 68425499329760678 wei WETH), aur PancakeSwap V2
//     USDT/WBNB pair se (100 USDT -> 220618668652430975 wei WBNB).
//   - V3 quoter (ETH) ne bhi wahi quote diya tha (68430965527651578),
//     V2 formula se 0.008% andar — isliye formula sahi hai.

import 'package:flutter_test/flutter_test.dart';
import 'package:usdt_wallet_app/config.dart';
import 'package:usdt_wallet_app/services/direct_swap_service.dart';
import 'package:usdt_wallet_app/services/evm_service.dart';

void main() {
  const usdc = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
  const weth = '0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2';
  const router = '0x111111125421cA6dc452d289314280a0f8842A65';

  group('Router + config addresses (live verify kiye hue)', () {
    test('router V6 address dono chains par same hai', () {
      expect(DirectSwapService.routerAddress, router);
      expect(DirectSwapConfig.routerV6, router);
    });

    test('V2/V3 factory + quoter addresses set hain', () {
      expect(DirectSwapConfig.uniswapV2Factory,
          '0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f');
      expect(DirectSwapConfig.pancakeV2Factory,
          '0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73');
      expect(DirectSwapConfig.uniswapV3Factory,
          '0x1F98431c8aD98523631AE4a59f267346ea31F984');
      expect(DirectSwapConfig.pancakeV3Factory,
          '0x0BFbCF9fa4f9C56B0F40a671Ad40E0805A091865');
      expect(DirectSwapConfig.uniswapQuoter,
          '0xb27308f9F90D607463bb33eA1BeBb41C27CE5AB6');
      expect(DirectSwapConfig.pancakeQuoterV2,
          '0xB048Bbc1Ee6b733FFfCFb9e9CeF7375518e25997');
    });

    test('V2 fee numerators: Uniswap 0.3%, PancakeSwap 0.25%', () {
      expect(DirectSwapConfig.uniswapV2Numerator, 997000000);
      expect(DirectSwapConfig.pancakeV2Numerator, 997500000);
    });
  });

  group('dex word — asli on-chain txs se bit-for-bit match', () {
    test('V2, zeroForOne=0: real tx1 ka dex word banta hai', () {
      final dex = DirectSwapService.buildDexV2(
        pool: '0x6d74443bb2d50785989a7212ebfd3a8dbabd1f60',
        numerator: 997000000,
        zeroForOne: false,
      );
      expect(
        dex.toRadixString(16).padLeft(64, '0'),
        '08000000000000003b6d03406d74443bb2d50785989a7212ebfd3a8dbabd1f60',
      );
    });

    test('V2, zeroForOne=1: real tx3 ka dex word banta hai', () {
      final dex = DirectSwapService.buildDexV2(
        pool: '0xbe69eb8ee10b3b51f9cdb4aa0d4c7fe83971a650',
        numerator: 997000000,
        zeroForOne: true,
      );
      expect(
        dex.toRadixString(16).padLeft(64, '0'),
        '08800000000000003b6d0340be69eb8ee10b3b51f9cdb4aa0d4c7fe83971a650',
      );
    });

    test('V3, zeroForOne=1: real tx2 ka dex word banta hai', () {
      final dex = DirectSwapService.buildDexV3(
        pool: '0x3416cf6c708da44db2624d63ea0aaef7113527c6',
        zeroForOne: true,
      );
      expect(
        dex.toRadixString(16).padLeft(64, '0'),
        '2880000000000000000000003416cf6c708da44db2624d63ea0aaef7113527c6',
      );
    });

    test('V2 numerator 0 hota to bhi 997M hi hota (router default)', () {
      // Router source: numerator 0 ho to _UNISWAP_V2_DEFAULT_NUMERATOR
      // (997_000_000) use hota hai — isliye explicit 997M hi bhejte hain.
      final dex = DirectSwapService.buildDexV2(
        pool: '0x6d74443bb2d50785989a7212ebfd3a8dbabd1f60',
        numerator: 997000000,
        zeroForOne: false,
      );
      // bits 160-191 (chars 16-23) = 997000000 = 0x3b6d0340.
      final hex = dex.toRadixString(16).padLeft(64, '0');
      expect(hex.substring(16, 24), '3b6d0340');
    });

    test('protocol bits: V2 = 0, V3 = 1 (bits 253-255)', () {
      final v2 = DirectSwapService.buildDexV2(
        pool: '0x6d74443bb2d50785989a7212ebfd3a8dbabd1f60',
        numerator: 997000000,
        zeroForOne: false,
      );
      final v3 = DirectSwapService.buildDexV3(
        pool: '0x3416cf6c708da44db2624d63ea0aaef7113527c6',
        zeroForOne: false,
      );
      expect((v2 >> 253).toInt(), 0);
      expect((v3 >> 253).toInt(), 1);
    });
  });

  group('unoswap / approve / allowance calldata', () {
    test('unoswap: selector 0x83800a8e + 4 words, 266 chars', () {
      final dex = DirectSwapService.buildDexV2(
        pool: '0x6d74443bb2d50785989a7212ebfd3a8dbabd1f60',
        numerator: 997000000,
        zeroForOne: false,
      );
      final data = DirectSwapService.encodeUnoswap(
        token: usdc,
        amount: BigInt.from(100000000), // 100 USDC
        minReturn: BigInt.one,
        dex: dex,
      );
      expect(
        data,
        '0x83800a8e'
        '000000000000000000000000a0b86991c6218b36c1d19d4a2e9eb0ce3606eb48'
        '0000000000000000000000000000000000000000000000000000000005f5e100'
        '0000000000000000000000000000000000000000000000000000000000000001'
        '08000000000000003b6d03406d74443bb2d50785989a7212ebfd3a8dbabd1f60',
      );
      expect(data.length, 266);
    });

    test('approve: selector 0x095ea7b3 + router + amount', () {
      final data = DirectSwapService.encodeApprove(
        spender: router,
        amount: BigInt.from(100000000),
      );
      expect(
        data,
        '0x095ea7b3'
        '000000000000000000000000111111125421ca6dc452d289314280a0f8842a65'
        '0000000000000000000000000000000000000000000000000000000005f5e100',
      );
    });

    test('allowance: selector 0xdd62ed3e + owner + router', () {
      final data = DirectSwapService.encodeAllowance(
        owner: '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266',
        spender: router,
      );
      expect(
        data,
        '0xdd62ed3e'
        '000000000000000000000000f39fd6e51aad88f6f4ce6ab8827279cfffb92266'
        '000000000000000000000000111111125421ca6dc452d289314280a0f8842a65',
      );
    });

    test('getPair / getPool selectors sahi hain', () {
      expect(
        DirectSwapService.encodeGetPair(usdc, weth),
        '0xe6a43905'
        '000000000000000000000000a0b86991c6218b36c1d19d4a2e9eb0ce3606eb48'
        '000000000000000000000000c02aaa39b223fe8d0a0e5c4f27ead9083c756cc2',
      );
      final pool = DirectSwapService.encodeGetPool(usdc, weth, 3000);
      expect(pool.startsWith('0x1698ee82'), isTrue);
      expect(pool.endsWith('0000000000000000000000000000000000000000000000000000000000000bb8'),
          isTrue);
    });

    test('V3 quote calldata: ETH V1 (f7729d43), BSC V2 struct (c6a5026a)',
        () {
      final eth = DirectSwapService.encodeV3Quote(
        chainId: 1,
        tokenIn: usdc,
        tokenOut: weth,
        fee: 3000,
        amountIn: BigInt.from(100000000),
      );
      expect(eth.startsWith('0xf7729d43'), isTrue);
      expect(eth.length, 2 + 8 + 64 * 5);
      final bsc = DirectSwapService.encodeV3Quote(
        chainId: 56,
        tokenIn: '0x55d398326f99059fF775485246999027B3197955',
        tokenOut: '0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c',
        fee: 2500,
        amountIn: BigInt.from(100) * BigInt.from(10).pow(18),
      );
      expect(bsc.startsWith('0xc6a5026a'), isTrue);
      expect(bsc.length, 2 + 8 + 64 * 5);
    });
  });

  group('V2 quote formula — live reserves se', () {
    test('100 USDC -> WETH (Uniswap V2, live reserves)', () {
      final out = DirectSwapService.v2QuoteFromReserves(
        amountIn: BigInt.from(100000000),
        reserve0: BigInt.parse('7823143958175'), // USDC reserve
        reserve1: BigInt.parse('5369201140311012437059'), // WETH reserve
        zeroForOne: true, // USDC = token0
        numerator: 997000000,
      );
      expect(out, BigInt.parse('68425499329760678'));
    });

    test('1 WETH -> USDC (reverse direction, zeroForOne=false)', () {
      final out = DirectSwapService.v2QuoteFromReserves(
        amountIn: BigInt.parse('1000000000000000000'), // 1 WETH
        reserve0: BigInt.parse('7823143958175'),
        reserve1: BigInt.parse('5369201140311012437059'),
        zeroForOne: false,
        numerator: 997000000,
      );
      expect(out, BigInt.parse('1452399766')); // ~1452.40 USDC
    });

    test('100 USDT -> WBNB (PancakeSwap V2, live reserves)', () {
      final out = DirectSwapService.v2QuoteFromReserves(
        amountIn: BigInt.from(100) * BigInt.from(10).pow(18),
        reserve0: BigInt.parse('6673445390148960698438369'), // USDT
        reserve1: BigInt.parse('14759986406130973387420'), // WBNB
        zeroForOne: true, // USDT = token0
        numerator: 997500000, // PancakeSwap 0.25%
      );
      expect(out, BigInt.parse('220618668652430975'));
    });

    test('amount 0 ho to quote 0', () {
      final out = DirectSwapService.v2QuoteFromReserves(
        amountIn: BigInt.zero,
        reserve0: BigInt.parse('7823143958175'),
        reserve1: BigInt.parse('5369201140311012437059'),
        zeroForOne: true,
        numerator: 997000000,
      );
      expect(out, BigInt.zero);
    });
  });

  group('minReturn (slippage)', () {
    test('1% slippage: 68425499329760678 -> 67741244336463071', () {
      expect(
        DirectSwapService.minReturnFor(
          BigInt.parse('68425499329760678'),
          0.01,
        ),
        BigInt.parse('67741244336463071'),
      );
    });

    test('0% slippage: minReturn = amountOut', () {
      expect(
        DirectSwapService.minReturnFor(BigInt.from(1000000), 0),
        BigInt.from(1000000),
      );
    });
  });

  group('eth_call result parsing (live hex se)', () {
    test('parseReserves: live getReserves hex se dono reserves', () {
      final (r0, r1) = DirectSwapService.parseReserves(
        '0x0000000000000000000000000000000000000000000000000000071d77b7769f'
        '00000000000000000000000000000000000000000000012310a255ddb42c6c43'
        '000000000000000000000000000000000000000000000000000000006b17104b',
      );
      expect(r0, BigInt.parse('7823143958175'));
      expect(r1, BigInt.parse('5369201140311012437059'));
    });

    test('parseAddress: pair address + zero address', () {
      expect(
        DirectSwapService.parseAddress(
          '0x000000000000000000000000b4e16d0168e52d35cacd2c6185b44281ec28c9dc',
        ),
        '0xb4e16d0168e52d35cacd2c6185b44281ec28c9dc',
      );
      expect(
        DirectSwapService.parseAddress(
          '0x0000000000000000000000000000000000000000000000000000000000000000',
        ),
        '0x0000000000000000000000000000000000000000',
      );
    });

    test('parseUint256: quoter result ka pehla word', () {
      expect(
        DirectSwapService.parseUint256(
          '0x00000000000000000000000000000000000000000000000000f31d99bfe9a4fa',
        ),
        BigInt.parse('68430965527651578'), // V3 quoter, 100 USDC -> WETH
      );
    });

    test('adhura result ho to throw karta hai', () {
      expect(
        () => DirectSwapService.parseUint256('0x1234'),
        throwsA(isA<Exception>()),
      );
      expect(
        () => DirectSwapService.parseReserves('0x1234'),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('buildApproveTx / buildSwapTx (OneInchTx reuse)', () {
    // DirectSwapService instance banao — constructor network call nahi
    // karta (sirf config leta hai), isliye unit test me safe hai.
    test('approve tx: to = token, value = 0, data = approve calldata', () {
      final service = DirectSwapService(
        EvmService.ethereum(),
        chainId: 1,
      );
      final tx = service.buildApproveTx(
        token: '0xdac17f958d2ee523a2206206994597c13d831ec7', // USDT ERC20
        amount: BigInt.from(5000000),
      );
      expect(tx.to, '0xdac17f958d2ee523a2206206994597c13d831ec7');
      expect(tx.valueWei, BigInt.zero);
      expect(tx.data.startsWith('0x095ea7b3'), isTrue);
      // data me router (spender) + amount dono hain.
      expect(tx.data.contains('111111125421ca6dc452d289314280a0f8842a65'),
          isTrue);
      expect(tx.data.endsWith('00000000000000000000000000000000000000000000000000000000004c4b40'),
          isTrue); // 5000000 = 0x4c4b40
    });

    test('swap tx: to = router V6, value = 0, data = unoswap calldata', () {
      final service = DirectSwapService(
        EvmService.ethereum(),
        chainId: 1,
      );
      final dex = DirectSwapService.buildDexV2(
        pool: '0x6d74443bb2d50785989a7212ebfd3a8dbabd1f60',
        numerator: 997000000,
        zeroForOne: false,
      );
      final tx = service.buildSwapTx(
        token: usdc,
        amount: BigInt.from(100000000),
        minReturn: BigInt.parse('67741244336463071'),
        dexHex: '0x${dex.toRadixString(16).padLeft(64, '0')}',
      );
      expect(tx.to, router);
      expect(tx.valueWei, BigInt.zero);
      expect(tx.data.startsWith('0x83800a8e'), isTrue);
      expect(tx.data.length, 266);
      // dataBytes (sign karne ke liye) sahi bytes deta hai.
      expect(tx.dataBytes.length, 132);
      expect(tx.dataBytes[0], 0x83);
      expect(tx.dataBytes[1], 0x80);
      expect(tx.dataBytes[2], 0x0a);
      expect(tx.dataBytes[3], 0x8e);
    });
  });
}
