// Auto signout — app 2 months tak open nahi hua to wallet phone se
// logout ho jata hai (Vinay final, 2026-12-07).
//
//   - Rule APP OPEN par hai, transaction par nahi: app 2 months tak
//     khula hi nahi to signout. Transaction se koi matlab nahi.
//   - Signout ke baad login SIRF seed se hota hai (Welcome -> Import
//     wallet, 12 words). PIN/biometric se wapas login nahi hota.
//   - "Open" = app start (WalletGate._checkWallet) — har start par aaj
//     ki date save hoti hai. Pehli baar (koi date nahi) to signout nahi.
//   - Recovery wallet aur owner PIN ko nahi chhedta — sirf main/multi
//     wallets phone se hat-te hain. Logout date record hoti hai taaki
//     seed-backup ki 3-month recovery window wahin se shuru ho.
//
// 2 months = calendar months (SeedBackupPolicy jaisa — month-end clamp:
// 31 Jan + 2 months = 31 Mar, 31 Dec + 2 months = 28/29 Feb).

import 'package:shared_preferences/shared_preferences.dart';

class InactivityService {
  /// Kitne months baad auto signout ho.
  static const int inactivityMonths = 2;

  /// Last app-open (millis since epoch) — SharedPreferences.
  static const String lastOpenKey = 'last_app_open_at_ms';

  /// [date] me [months] calendar months jodo — month-end clamp ke saath.
  static DateTime addMonths(DateTime date, int months) {
    final totalMonths = date.month - 1 + months;
    final year = date.year + totalMonths ~/ 12;
    final month = totalMonths % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = date.day > lastDay ? lastDay : date.day;
    return DateTime(
      year,
      month,
      day,
      date.hour,
      date.minute,
      date.second,
      date.millisecond,
      date.microsecond,
    );
  }

  /// True jab [lastOpen] se [inactivityMonths] guzar gaye hon.
  /// [lastOpen] null ho (pehli baar) to false — signout nahi.
  static bool isInactiveAt(DateTime? lastOpen, DateTime now) {
    if (lastOpen == null) return false;
    final deadline = addMonths(lastOpen, inactivityMonths);
    return !now.isBefore(deadline);
  }

  /// Aaj app khula — date save karo.
  Future<void> recordOpen({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      lastOpenKey,
      (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
  }

  /// Last app-open date, ya null (pehli baar).
  Future<DateTime?> lastOpen() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(lastOpenKey);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// True jab app 2 months tak open nahi hua ho.
  Future<bool> isInactive({DateTime? now}) async {
    final last = await lastOpen();
    return isInactiveAt(last, now ?? DateTime.now());
  }
}
