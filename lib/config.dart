// Network settings for the USDT wallet.
//
// HOW TO SWITCH NETWORK:
//   Change ONE line below: `currentNetwork = TronNetwork.mainnet;`
//   That is all. Every screen and service reads from here.
//
// WHY TRON (TRC20) IS THE DEFAULT:
//   - A USDT transfer on Tron costs about $1-2 in fees.
//   - The same transfer on Ethereum (ERC20) usually costs $5-20.
//   - TRC20 is the most used USDT network in India.
//   To add Ethereum later you would need a different stack (web3dart +
//   an Ethereum RPC), so this starter stays Tron-only on purpose.

enum TronNetwork { mainnet, nile }

class TronConfig {
  // *** MAINNET LIVE (Vinay final, 2026-12-08) — real money. ***
  static const TronNetwork currentNetwork = TronNetwork.mainnet;

  static bool get isTestnet => currentNetwork == TronNetwork.nile;

  static String get networkName =>
      isTestnet ? 'Nile Testnet' : 'Mainnet';

  /// TronGrid API address for the current network.
  static String get baseUrl => isTestnet
      ? 'https://nile.trongrid.io'
      : 'https://api.trongrid.io';

  /// Nile testnet fallback endpoint (verified working).
  /// Some WiFi networks fail the DNS lookup for nile.trongrid.io even
  /// though the server is up, so requests retry once here before giving
  /// up. Mainnet has no fallback yet — add one the same way when needed.
  static const String nileFallbackBaseUrl = 'https://api.nileex.io';

  /// Last-resort connectivity fallback (main TronGrid endpoint).
  /// Sirf tab use hota hai jab Nile ke dono host (nile.trongrid.io aur
  /// api.nileex.io) DNS par fail ho jayein — us phone ke network par
  /// ye teesra host resolve ho sakta hai. NOTE: ye MAINNET endpoint hai,
  /// isliye Nile contract calls yahan koi result nahi deti — balance
  /// reads fail hote hain aur Home par chhota friendly message dikhta
  /// hai (raw DNS error kabhi nahi). Koi galat balance nahi dikhta.
  static const String lastResortBaseUrl = 'https://api.trongrid.io';

  /// Base URLs to try, in order: primary first, then fallbacks.
  /// Mainnet currently has only the primary URL.
  static List<String> get baseUrls {
    if (isTestnet) return [baseUrl, nileFallbackBaseUrl, lastResortBaseUrl];
    return [baseUrl];
  }

  /// USDT token contract on the current network.
  ///
  /// Mainnet address is the official Tether contract (TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t).
  /// Nile testnet address is TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf.
  /// WARNING: some older guides list a different Nile address
  /// (TXLAQ63Xg1NAzckPwKHvzw7CSEmLMEqcdj). Always confirm the test
  /// contract on nile.tronscan.org before you send anything.
  static String get usdtContract => isTestnet
      ? 'TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf' // USDT on Nile testnet
      : 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t'; // USDT on mainnet (official)

  /// USDT has 6 decimals: 1 USDT = 1,000,000 smallest units.
  static const int usdtDecimals = 6;

  /// Maximum fee the app allows for one transfer, in SUN (1 TRX = 1,000,000 SUN).
  /// 100 TRX is only the limit — a normal TRC20 transfer burns much less
  /// (usually TRX for energy + a little bandwidth). On Nile, faucet TRX pays it.
  static const int feeLimitSun = 100000000;

  // TronGrid API key — NEVER paste a real key here, this repo is public.
  // The key comes from a GitHub repo secret at build time:
  //   repo Settings -> Secrets -> TRONGRID_API_KEY (the "Vybed" key),
  //   and the workflow passes it with --dart-define (see build-apk.yml).
  // Local builds without --dart-define get '' (keyless, low rate limit).
  // Without a key the app still works, but TronGrid limits you to very
  // few requests per second. With the free key you get 100,000 requests/day.
  static const String tronGridApiKey =
      String.fromEnvironment('TRONGRID_API_KEY', defaultValue: '');

  // ---------------------------------------------------------------------------
  // RECOVERY WALLET (special wallet) — safety net for wrong-network sends.
  // ---------------------------------------------------------------------------
  // NO external address is pasted here. The recovery wallet lives
  // INSIDE this app (see lib/services/recovery_wallet_service.dart):
  // it has its own 12-word seed, its own Tron address and its own
  // private key, saved in secure storage under DIFFERENT keys from the
  // main wallet — so the two wallets can never get mixed up.
  //
  // Kya karta hai ye?
  //   - Sahi address + sahi network ho to kuch nahi badalta: paise seedha
  //     usi address par jate hain, recovery wallet ko chhua bhi nahi jata.
  //   - Sirf jab network mismatch dikhe (jaise TRC20 select hai lekin
  //     address 0x... ERC20 ka hai), tabhi Send popup me do button
  //     aate hain: [Recovery wallet me bhejo] aur
  //     [Phir bhi usi address par bhejo]. Pehla dabane par paise
  //     in-app recovery wallet par jate hain — galat address par nahi.
  //   - Ye sirf isliye kaam karta hai kyunki app transaction ko SIGN
  //     karne se PEHLE destination badal deti hai. Blockchain khud
  //     kabhi redirect nahi karta: ek baar sign + broadcast ho gaya,
  //     to paise usi address par jate hain jo transaction me likha hai.
  //   - Recovery wallet SIRF OWNER khol sakta hai — owner PIN +
  //     biometric lock (lib/services/owner_lock_service.dart,
  //     lib/screens/recovery_wallet_screen.dart). Bina PIN/biometric
  //     ke uska balance, address, seed ya history kuch nahi dikhta.
  //   - Agar recovery wallet abhi banaya hi nahi gaya, to
  //     [Recovery wallet me bhejo] button disabled rehta hai
  //     ("Recovery wallet set nahi hai") aur user sirf usi address
  //     par bhej sakta hai — ya Cancel kar sakta hai.
  //   - Recovery wallet me aaye paise wapas dene ka tareeka README me
  //     likha hai (user support ko transaction hash dega, owner
  //     recovery wallet khol kar uske sahi address par wapas bhejega).
  //
  // NOTE for the owner: recovery wallet ka seed SIRF tumhare paas safe
  // rahe. Usi seed se paise wapas milenge — PIN bhool jao to seed se
  // PIN dobara set kar sakte ho, lekin seed bhi kho gaya to paise
  // hamesha ke liye gaye.

  /// Link to a transaction on the explorer for the current network.
  static String txExplorerUrl(String txId) => isTestnet
      ? 'https://nile.tronscan.org/#/transaction/$txId'
      : 'https://tronscan.org/#/transaction/$txId';
}

// ---------------------------------------------------------------------------
// SWAP (Exchange) — USDT <-> TRX on Tron via SunSwap V2, testnet first.
// ---------------------------------------------------------------------------
/// Swap / exchange settings. Sab kuch yahin se badalta hai.
///
/// OWNER PROFIT (service fee) — PERMANENT 0.09% (Vinay final, 2026-11-20).
///   Ye fee kabhi badalni nahi hai — na 0.5% wapas, na koi aur rate.
///   Har swap par [swapServiceFeePercent] fee lagti hai (0.09%).
///   Fee USI COIN me kat-ti hai jo swap ho raha hai — jaise 100 USDT
///   swap karo to 0.09 USDT fee, aur sirf 99.91 USDT swap hota hai.
///   TRX swap karo to fee TRX me kategi. Alag coin (BNB ya koi aur)
///   me fee nahi lagti — user ko fee ke liye alag coin nahi chahiye.
///   Fee ka paisa kahan jata hai:
///   - Agar [ownerFeeWalletAddress] set hai (tumhara TRC20 address), to
///     swap confirm hote hi fee alag se us address par bhej di jati hai
///     (usi coin me — USDT ho to USDT, TRX ho to TRX).
///   - Agar khaali hai (default), to fee COLLECT NAHI HOTI — fee ka hissa
///     user ke wallet me hi rehta hai (usne kam swap kiya). UI me ye saaf
///     likha hota hai, taaki koi galat profit na dikhe.
///   Network fee (TRX gas) alag hai — wo Tron ko jata hai, owner ko nahi.
class SwapConfig {
  /// Service fee, fraction me: 0.0009 = 0.09% (PERMANENT — Vinay final).
  /// Screen par % me dikhta hai. Fee usi coin me kategi jo swap ho
  /// raha hai (From coin) — alag coin nahi chahiye.
  static const double swapServiceFeePercent = 0.0009;

  /// Slippage: rate thoda badal jaye to bhi swap chalega, is % tak.
  /// 0.01 = 1%. Min. receive = estimated * (1 - slippage).
  static const double swapSlippagePercent = 0.01;

  /// Owner ka fee wallet (TRC20 address, T... se shuru).
  /// TODO: Apna TRC20 address yahan paste karo — tabhi swap fee tumhe
  /// milegi. Khaali chhoda to fee collect nahi hogi (README dekho).
  /// Ise kabhi public repo me mainnet address ke saath commit mat karo
  /// jab tak tum ye public karna na chaho — ye sirf fee receive karta
  /// hai, isse paise nikaale nahi ja sakte, phir bhi address public
  /// karna tumhari marzi hai.
  static const String ownerFeeWalletAddress = '';

  /// SunSwap V2 router — USDT<->TRX swap execute karne ke liye.
  /// Mainnet / Nile addresses sunswapteam/sunswap2.0-contracts repo ki
  /// deployment table se liye gaye hain (2026-11-19 ko check kiye).
  /// ⚠️ PEHLE SWAP SE PEHLE tronscan.org par VERIFY kar lo — router
  /// address galat hua to swap fail hoga (paise nahi jayenge, sirf
  /// thodi TRX fee jalegi). Ek line yahin badalni hai agar alag ho.
  static String get sunSwapRouter => TronConfig.isTestnet
      ? 'TMn1qrmYUMSTXo9babrJLzepKZoPC7M6Sy' // SunSwap V2 router, Nile
      : 'TNJVzGqKBWkJxJB5XYSqGAwUTV15U24pPq'; // SunSwap V2 router, mainnet

  /// Wrapped TRX (WTRX) — TRX ko swap path me use karne ke liye.
  /// Mainnet / Nile addresses SunSwap V3 docs (DeepWiki) se liye gaye
  /// hain — V2 ke liye bhi WTRX yahi hota hai, phir bhi Tronscan par
  /// verify kar lo (router address wali warning yahan bhi lagu hai).
  static String get wtrxContract => TronConfig.isTestnet
      ? 'TYsbWxNnyTgsZaTFaue9hqpxkU3Fkco94a' // WTRX, Nile
      : 'TNUC9Qb1rRpS5CbWLmNMxXBjyFoydXjWFR'; // WTRX, mainnet

  /// Swap confirm hone ka wait (approve ke baad) — zyada se zyada.
  static const Duration approveWaitTimeout = Duration(seconds: 60);
}

// ---------------------------------------------------------------------------
// 1INCH SWAP API — Ethereum + BNB Smart Chain par swap (2026-12-08).
// ---------------------------------------------------------------------------
/// 1inch (Classic Swap API v6.1) settings — ETH/BSC swap execute ke liye.
///
///   - 1inch ek DEX aggregator hai (Uniswap/PancakeSwap jaisi saari
///     liquidity ek jagah) — bina company, bina KYC, bina GST, bina
///     apne server ke. App seedha 1inch API aur blockchain se baat
///     karta hai.
///   - TRON NAHI: 1inch Tron support NAHI karta (sirf EVM chains +
///     Solana). Tron par swap SunSwap V2 se hi chalta hai (pehle se
///     live hai, wahi rahega).
///   - API KEY: free key 1inch Developer Portal (portal.1inch.dev) se
///     milti hai (email se account banao). Key repo secret
///     ONEINCH_API_KEY me set hoti hai aur build me --dart-define se
///     aati hai (build-apk.yml dekho) — value kabhi code/chat/file/log
///     me mat likhna.
///   - Key set nahi ho to ETH/BSC swap quote-only rehta hai (sirf rate
///     dikhta hai) — kabhi fake swap nahi (SwapService dekho).
class OneInchConfig {
  /// 1inch Dev Portal API key — NEVER paste a real key here, this repo
  /// is public. The key comes from a GitHub repo secret at build time
  /// (Settings -> Secrets -> ONEINCH_API_KEY) via --dart-define.
  /// Local builds without --dart-define get '' (swap quote-only).
  static const String apiKey =
      String.fromEnvironment('ONEINCH_API_KEY', defaultValue: '');

  /// 1inch Dev Portal API base (Swap API v6.1).
  static const String baseUrl = 'https://api.1inch.dev';

  /// Key set hui ya nahi (swap execute sirf tabhi).
  static bool get isConfigured => apiKey.isNotEmpty;

  /// Native coin (ETH/BNB) ka 1inch address.
  static const String nativeTokenAddress =
      '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';

  /// Ethereum mainnet chain id (1inch ke liye).
  static const int ethereumChainId = 1;

  /// BNB Smart Chain mainnet chain id (1inch ke liye).
  static const int bscChainId = 56;
}

// ---------------------------------------------------------------------------
// DIRECT SWAP — 1inch Aggregation Router V6 ko seedha call (bina API).
// Mr. Wrong ka order (2026-12-08): "Direct contract calls kar do, bina
// limit ke" — 1inch free plan ki limit sirf 5 hai, isliye API ki jagah
// router contract ko seedha call karte hain (DirectSwapService dekho).
//
// Saare addresses live verify kiye hue hain (2026-12-08, eth_getCode /
// eth_call se — factory getPair/getPool, quoter quote, token0, fee):
//   - Router V6: dono chains par same address, code dono par hai.
//   - V2 factory: Uniswap V2 (ETH) / PancakeSwap V2 (BSC).
//   - V3 factory: Uniswap V3 (ETH) / PancakeSwap V3 (BSC).
//   - V3 quoter: Uniswap V1 Quoter (ETH) / PancakeSwap QuoterV2 (BSC).
//   - V2 numerator: Uniswap 0.3% (997M) / PancakeSwap 0.25% (997.5M).
//   - V3 fee tiers: Uniswap [3000, 500, 10000, 100] / Pancake
//     [500, 2500, 10000, 100] (Pancake me 3000 ki jagah 2500 hota hai).
class DirectSwapConfig {
  /// 1inch Aggregation Router V6 — har EVM chain par same address.
  static const String routerV6 =
      '0x111111125421cA6dc452d289314280a0f8842A65';

  /// Uniswap V2 factory (Ethereum).
  static const String uniswapV2Factory =
      '0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f';

  /// PancakeSwap V2 factory (BSC).
  static const String pancakeV2Factory =
      '0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73';

  /// Uniswap V3 factory (Ethereum).
  static const String uniswapV3Factory =
      '0x1F98431c8aD98523631AE4a59f267346ea31F984';

  /// PancakeSwap V3 factory (BSC).
  static const String pancakeV3Factory =
      '0x0BFbCF9fa4f9C56B0F40a671Ad40E0805A091865';

  /// Uniswap V1 Quoter (Ethereum) — quoteExactInputSingle (5 args).
  static const String uniswapQuoter =
      '0xb27308f9F90D607463bb33eA1BeBb41C27CE5AB6';

  /// PancakeSwap QuoterV2 (BSC) — quoteExactInputSingle (struct).
  static const String pancakeQuoterV2 =
      '0xB048Bbc1Ee6b733FFfCFb9e9CeF7375518e25997';

  /// Uniswap V2 fee numerator (denominator 1e9) — 0.3%.
  static const int uniswapV2Numerator = 997000000;

  /// PancakeSwap V2 fee numerator (denominator 1e9) — 0.25%.
  static const int pancakeV2Numerator = 997500000;

  /// Uniswap V3 fee tiers (jo zyada de wahi route chunta hai).
  static const List<int> uniswapV3Fees = [3000, 500, 10000, 100];

  /// PancakeSwap V3 fee tiers (jo zyada de wahi route chunta hai).
  static const List<int> pancakeV3Fees = [500, 2500, 10000, 100];
}

// ---------------------------------------------------------------------------
// MONTHLY WALLET FEE — $0.01 FLAT per month (Vinay final, 2026-11-20).
// Pehle 0.001% socha tha, phir Vinay ne flat $0.01 kar diya.
// ---------------------------------------------------------------------------
/// Monthly wallet fee — har mahine $0.01 FLAT, balance se koi lena-dena
/// nahi (100 USDT ho ya 10,000 USDT, fee wahi $0.01).
///
///   - Kitni: $0.01 per month = **0.01 USDT** (USDT dollar se pegged
///     hai, isliye $0.01 = 0.01 USDT).
///   - Kis par: main wallet ke USDT balance par (Tron USDT).
///   - Kab: har mahine ke **aakhri din** (month-end), us mahine ki fee.
///   - Kahan jayegi: owner fee wallet
///     ([SwapConfig.ownerFeeWalletAddress] — wahi address jahan swap
///     fee jati hai). Address khaali ho to fee collect nahi hoti.
///   - User ko pehle se dikhe: Home screen par fee card me — kitni,
///     kab, kis coin me — sab saaf likha hota hai.
///
/// ⚠️ HONEST LIMIT — DEDUCTION ABHI AUTOMATIC NAHI HOTA:
///   Bina server ke app khud user ke on-chain balance se fee NAHI kaat
///   sakta — blockchain se paise nikalne ke liye ya to user ko signed
///   transaction karni padti hai, ya custodial server chahiye. Isliye
///   app abhi sirf fee CALCULATE karke dikhata hai (kitni + kab) —
///   balance se kuch kaat-ta NAHI hai, aur koi fake deduction, fake
///   history ya fake "fee paid" kabhi nahi dikhata. Asli deduction ke
///   liye server/custodial step banega, tab ye note update hoga.
///   (Calculation: lib/services/monthly_fee_service.dart dekho.)
class MonthlyFeeConfig {
  /// Flat monthly fee, USDT me: 0.01 USDT = $0.01.
  static const double monthlyFeeUsdt = 0.01;

  /// Fee kis coin me: USDT.
  static const String feeCoinSymbol = 'USDT';

  /// Fee kab: har mahine ke aakhri din.
  static const String feeDueRule = 'Last day of every month';
}

// ---------------------------------------------------------------------------
// SEED BACKUP + AGREEMENT POLICY — Vinay FINAL (2026-11-20).
// Final rule, bilkul waisa hi jaisa final hua tha (paraphrase nahi):
//   - Wallet banega hi seed se, without Gmail and any other proofs.
//   - Seed server par PERMANENT rahegi (3 months tak nahi, permanent).
//   - Verification ONLY by the real original phone the wallet was created
//     on (same device).
//   - Real user ko seed owner se sirf 3 months ke andar milegi, AFTER
//     wallet logout (logout day se 3 months, wallet creation day se
//     nahi); uske baad owner kisi ko seed nahi dega, seed server par
//     saved rehne ke baad bhi.
//   - Agreement me 2 tickmarks — pehla agreement tick, uske baad dusra
//     tickmark show hoga usme seed-backup note likha hoga.
//   - "Your seed backup is saved."
// UI NOTE (Mr. Wrong, 2026-12-08): UI me time mention nahi — na 1 din,
// na 3 months, na permanent. Rule code me waise hi hai.
// Poora rule + enforcement: lib/services/seed_backup_service.dart
// (SeedBackupPolicy — wahi single source hai, yahan dobara mat likho).
// Server stub: server/seed-backup-worker.js (STUB — deploy nahi hua).
// ---------------------------------------------------------------------------
/// Seed backup server settings. Khaali = server set nahi hai.
///
///   - [backupApiBaseUrl] khaali (default) ho to app seed backup server
///     par save NAHI karta — SeedBackupService `notConfigured` lautata
///     hai aur UI ye sach dikhata hai. Kabhi jhootha "saved" nahi.
///   - URL tabhi dalo jab worker deploy ho gaya ho (README section 6d).
///   - Server par sirf ENCRYPTED seed (ciphertext + IV) jata hai — plain
///     seed kabhi nahi. Backup key sirf phone par rehti hai.
///   - Recovery window: 3 months AFTER wallet logout (logout day se
///     3 months, wallet creation day se nahi). Window ke baad owner
///     kisi ko seed nahi dega, seed server par saved rehne ke baad bhi.
class SeedBackupConfig {
  /// Backup server ka base URL (Cloudflare Worker). Khaali = set nahi hai.
  /// TODO: Worker deploy karne ke baad yahan URL paste karo, jaise
  /// `https://seed-backup.example.workers.dev`.
  /// Real URL / token kabhi public repo me commit mat karo.
  static const String backupApiBaseUrl = '';

  /// Backup endpoint path (POST save, GET recover, DELETE delete).
  static const String backupPath = '/backup';

  /// Seed server par kitne time rehti hai: PERMANENT (3 months tak nahi).
  static const String retention = 'PERMANENT';

  /// Recovery window, logout ke baad: 3 months.
  static const int recoveryWindowMonths = 3;
}

// ---------------------------------------------------------------------------
// EVM NETWORKS — Ethereum (Sepolia testnet pehle) + BNB Smart Chain
// (BSC testnet pehle). Tron ke baad ye doosra aur teesra network hai.
// ---------------------------------------------------------------------------
/// Ek EVM chain ki poori pehchan. ETH aur BNB ka address EK HI hota hai
/// (dono 0x... EVM address hain, ek hi seed se bante hain) — lekin
/// balance, history aur gas har chain par ALAG hota hai. Isliye network
/// switch karte hi address wahi rehta hai, baaki sab badal jata hai.
///
/// TESTNET PEHLE: dono chains testnet par default hain. Mainnet ke liye
/// [isTestnet] ko false karo (neeche ek line) — aur tab bhi pehla
/// transfer chhota test amount se karo.
class EvmChainConfig {
  final String id; // 'ethereum' ya 'bsc'
  final String displayName; // 'Ethereum' / 'BNB Smart Chain'
  final int chainId; // Sepolia 11155111, BSC testnet 97
  final String rpcUrl; // PublicNode free RPC (no key) — rate-limited
  final String explorerBase; // tx link ke liye
  final String explorerApiBase; // history ke liye (Etherscan/BscScan)
  final String gasSymbol; // 'ETH' ya 'BNB'
  final bool isTestnet;

  const EvmChainConfig({
    required this.id,
    required this.displayName,
    required this.chainId,
    required this.rpcUrl,
    required this.explorerBase,
    required this.explorerApiBase,
    required this.gasSymbol,
    required this.isTestnet,
  });

  String txExplorerUrl(String txHash) => '$explorerBase/tx/$txHash';
}

/// Ethereum — MAINNET live (chain 1).
/// RPC: PublicNode free (https://ethereum-sepolia-rpc.publicnode.com,
/// 2026-11-19 ko verify kiya — eth_chainId 0xaa36a7 deta hai).
/// Apna Infura/Alchemy RPC use karna ho to [rpcUrlOverride] me dalo:
///   Sepolia Infura: https://sepolia.infura.io/v3/<API_KEY>
///   Sepolia Alchemy: https://eth-sepolia.g.alchemy.com/v2/<API_KEY>
class EthereumConfig {
  static const bool isTestnet = false;

  static EvmChainConfig get chain => EvmChainConfig(
        id: 'ethereum',
        displayName: 'Ethereum',
        chainId: isTestnet ? 11155111 : 1,
        rpcUrl: rpcUrlOverride.isNotEmpty
            ? rpcUrlOverride
            : isTestnet
                ? 'https://ethereum-sepolia-rpc.publicnode.com'
                : 'https://ethereum-rpc.publicnode.com',
        explorerBase:
            isTestnet ? 'https://sepolia.etherscan.io' : 'https://etherscan.io',
        // Etherscan API V2 (2026-12-07: V1 endpoints deprecated — live
        // verify kiya, V1 "switch to V2" bolta hai). Ek hi endpoint,
        // chainid se chain banti hai (Sepolia 11155111 / mainnet 1).
        // Ek free Etherscan key saari chains par chalti hai.
        explorerApiBase: 'https://api.etherscan.io/v2/api',
        gasSymbol: 'ETH',
        isTestnet: isTestnet,
      );

  /// Apna Infura/Alchemy RPC URL yahan dalo (khali = PublicNode free RPC).
  static const String rpcUrlOverride = '';

  /// Etherscan free API key — HISTORY ke liye chahiye (tx list).
  /// Bina key ke balance/send chalta hai, history nahi dikhegi.
  /// Free key: https://etherscan.io/apis (sign up → API Keys).
  /// V2 me ye ek key ETH + BSC dono chains par chalti hai.
  /// NEVER paste a real key here, this repo is public — the key comes
  /// from a GitHub repo secret at build time (Settings -> Secrets ->
  /// ETHERSCAN_API_KEY) via --dart-define (see build-apk.yml).
  static const String etherscanApiKey =
      String.fromEnvironment('ETHERSCAN_API_KEY', defaultValue: '');

  /// USDT ERC20 (Ethereum mainnet) — 0xdAC17F958D2ee523a2206206994597C13D831ec7
  /// (Tether, Etherscan se verify kiya 2026-11-19, 6 decimals).
  /// ⚠️ Sepolia testnet par is contract ka USDT NAHI hai — Sepolia par
  /// sirf ETH balance/send test karo. Mainnet par switch karne par hi
  /// ye contract use hoga (tab bhi pehle chhota test amount).
  static const String usdtErc20Contract =
      '0xdAC17F958D2ee523a2206206994597C13D831ec7';

  /// SHIB ERC20 (Ethereum mainnet) — 0x95aD61b0a150d79219dCF64E1E6Cc01f0B64C4cE
  /// (Etherscan se verify kiya 2026-11-19, 18 decimals). Sepolia par nahi hai.
  static const String shibContract =
      '0x95aD61b0a150d79219dCF64E1E6Cc01f0B64C4cE';
}

/// BNB Smart Chain — MAINNET live (chain 56).
/// RPC: PublicNode free (https://bsc-testnet-rpc.publicnode.com,
/// 2026-11-19 ko verify kiya — chain 97, explorer testnet.bscscan.com).
class BscConfig {
  static const bool isTestnet = false;

  static EvmChainConfig get chain => EvmChainConfig(
        id: 'bsc',
        displayName: 'BNB Smart Chain',
        chainId: isTestnet ? 97 : 56,
        rpcUrl: rpcUrlOverride.isNotEmpty
            ? rpcUrlOverride
            : isTestnet
                ? 'https://bsc-testnet-rpc.publicnode.com'
                : 'https://bsc-rpc.publicnode.com',
        explorerBase: isTestnet
            ? 'https://testnet.bscscan.com'
            : 'https://bscscan.com',
        // Etherscan API V2 (BscScan V1 bhi deprecated hai). chainid se
        // chain banti hai (BSC testnet 97 / mainnet 56). NOTE: V2 free
        // tier par BSC TESTNET (97) cover nahi hota — free key se bhi
        // "upgrade plan" aata hai; BSC mainnet (56) free tier par hai.
        explorerApiBase: 'https://api.etherscan.io/v2/api',
        gasSymbol: 'BNB',
        isTestnet: isTestnet,
      );

  /// Apna RPC URL yahan dalo (khali = PublicNode free RPC).
  static const String rpcUrlOverride = '';

  /// BSC history ke liye key — V2 me Etherscan ki ek hi free key
  /// saari chains (ETH + BSC) par chalti hai, isliye yahan Etherscan
  /// wali key hi use hogi (same ETHERSCAN_API_KEY secret, alag
  /// BscScan key nahi chahiye).
  static const String bscscanApiKey =
      String.fromEnvironment('ETHERSCAN_API_KEY', defaultValue: '');

  /// USDT BEP20 (BNB mainnet) — Binance-Peg USDT, 18 decimals.
  /// ⚠️ BSC testnet par is contract ka USDT NAHI hai — testnet par
  /// sirf BNB (tBNB) balance/send test karo. Mainnet par switch karne
  /// par hi ye contract use hoga (tab bhi pehle chhota test amount).
  static const String usdtBep20Contract =
      '0x55d398326f99059fF775485246999027B3197955';
}

// ---------------------------------------------------------------------------
// BUY USDT — fiat se USDT kharido (Transak on-ramp, 2026-11-20).
// ---------------------------------------------------------------------------
/// USDT Buy (on-ramp) settings — Transak widget se.
///
///   - Provider: **Transak** — India ke liye UPI deta hai (MoonPay /
///     Banxa / Mercuryo ke comparison me sirf Transak ka UPI tha),
///     aur international: card, Apple Pay, Google Pay, bank transfer.
///   - Payment methods **country ke hisaab se** dikhte hain (Buy screen
///     par country chuno): India = UPI + Card + Bank Transfer; USA/UK/
///     Europe = Card + Apple Pay + Google Pay + Bank Transfer; baaki
///     countries = Card + Apple Pay + Google Pay.
///   - KYC: Transak par pehli baar ID/PAN jaisi details se KYC karni
///     padegi — ye Transak karta hai, app nahi. Bina KYC ke buy nahi hoga.
///   - Fee + final rate: Transak checkout (widget) me dikhte hain — app
///     sirf CoinGecko se ESTIMATE dikhata hai, kabhi final rate nahi.
///   - API KEY: [transakApiKey] khaali (default) ho to Buy button
///     disabled rehta hai aur screen par setup steps dikhte hain — kabhi
///     fake buy nahi. Key Transak Partner Dashboard → Developers se
///     milti hai (staging key pehle, production key KYB ke baad).
///   - ⚠️ DEPRECATED DIRECT URL: Transak ne hosted widget URL me seedha
///     query params dalna deprecated kar diya hai — sahi tareeka backend
///     se Create Widget URL API (api-secret se) hai, jo 5-minute ka
///     single-use widgetUrl deta hai. Is app me abhi koi server/backend
///     nahi hai, isliye app seedha widget URL banata hai (staging test
///     ke liye kaam karta hai). Production me backend session API
///     banana hoga — tab ye section update hoga. API SECRET kabhi app
///     me mat dalo — wo sirf server par rehta hai.
class BuyConfig {
  /// Transak partner API key (public key — code me rakhna safe hai,
  /// Transak ke FAQ ke hisaab se apiKey sensitive nahi hai).
  /// TODO: Transak Partner Dashboard (https://dashboard.transak.com)
  /// → Environment: Staging → Developers → API key yahan paste karo.
  /// Production key tabhi dalo jab KYB approve ho gaya ho.
  /// Khaali = Buy setup nahi hai, button disabled rahega.
  static const String transakApiKey = '';

  /// 'staging' (default, TEST — asli paise nahi lagte) ya 'production'
  /// (REAL — asli paise lagenge, KYC + KYB chahiye).
  /// Staging par Transak ke test card / test PAN se test karo.
  static const String transakEnvironment = 'staging';

  /// Referrer domain (Transak dashboard me allow-listed domain/app).
  /// Staging par enforce nahi hota, phir bhi bharna achha hai.
  /// TODO: apna domain ya app package yahan dalo.
  static const String transakReferrerDomain = '';

  /// Widget base URL — environment ke hisaab se.
  static String get transakWidgetBaseUrl =>
      transakEnvironment == 'production'
          ? 'https://global.transak.com'
          : 'https://global-stg.transak.com';

  /// Buy setup hua ya nahi (key + environment).
  static bool get isConfigured =>
      transakApiKey.isNotEmpty &&
      (transakEnvironment == 'staging' ||
          transakEnvironment == 'production');

  /// Test mode? Staging = test, asli paise nahi lagte.
  static bool get isTestMode => transakEnvironment != 'production';
}
