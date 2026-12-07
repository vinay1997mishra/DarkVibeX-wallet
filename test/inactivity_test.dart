// Auto signout (2-month inactivity) tests — pure date logic +
// storage-backed recordOpen/isInactive. Koi network nahi.
// Run with: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usdt_wallet_app/services/inactivity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InactivityService.addMonths', () {
    test('2 months aage badhta hai', () {
      expect(
        InactivityService.addMonths(DateTime(2026, 10, 7, 12, 0), 2),
        DateTime(2026, 12, 7, 12, 0),
      );
    });

    test('saal badalta hai', () {
      expect(
        InactivityService.addMonths(DateTime(2026, 12, 7), 2),
        DateTime(2027, 2, 7),
      );
    });

    test('month-end clamp: 31 Jan + 2 months = 31 Mar', () {
      expect(
        InactivityService.addMonths(DateTime(2026, 1, 31), 2),
        DateTime(2026, 3, 31),
      );
    });

    test('month-end clamp: 31 Dec + 2 months = 28 Feb (2027)', () {
      expect(
        InactivityService.addMonths(DateTime(2026, 12, 31), 2),
        DateTime(2027, 2, 28),
      );
    });
  });

  group('InactivityService.isInactiveAt', () {
    test('pehli baar (koi date nahi) to inactive nahi', () {
      expect(
        InactivityService.isInactiveAt(null, DateTime(2026, 12, 7)),
        isFalse,
      );
    });

    test('2 months ke andar active hai', () {
      expect(
        InactivityService.isInactiveAt(
          DateTime(2026, 10, 8),
          DateTime(2026, 12, 7),
        ),
        isFalse,
      );
    });

    test('poore 2 months baad inactive hai', () {
      expect(
        InactivityService.isInactiveAt(
          DateTime(2026, 10, 7),
          DateTime(2026, 12, 7),
        ),
        isTrue,
      );
    });

    test('2 months se zyada baad inactive hai', () {
      expect(
        InactivityService.isInactiveAt(
          DateTime(2026, 9, 1),
          DateTime(2026, 12, 7),
        ),
        isTrue,
      );
    });
  });

  group('InactivityService (storage)', () {
    test('recordOpen -> isInactive round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final service = InactivityService();
      expect(await service.isInactive(), isFalse);
      await service.recordOpen(now: DateTime(2026, 10, 7));
      expect(
        await service.isInactive(now: DateTime(2026, 12, 6)),
        isFalse,
      );
      expect(
        await service.isInactive(now: DateTime(2026, 12, 7)),
        isTrue,
      );
      // Dobara open karne se window phir se shuru hoti hai.
      await service.recordOpen(now: DateTime(2026, 12, 7));
      expect(
        await service.isInactive(now: DateTime(2027, 1, 7)),
        isFalse,
      );
    });
  });
}
