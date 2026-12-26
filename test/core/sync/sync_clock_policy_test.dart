import 'package:flutter_test/flutter_test.dart';

import 'package:fsi_courier_app/core/sync/sync_clock_policy.dart';

/// Regression tests for full-vs-delta clock policy.
///
/// BUG (production): empty `local_deliveries` + non-zero `last_sync_time`
/// → delta sync → never refills → Home Deliveries/Failed/Misrouted stuck at 0.
void main() {
  group('resolveUpdatedSinceForSync', () {
    test('REGRESSION: empty DB + stale clock → null (force FULL sweep)', () {
      // Exactly the trap that zeroed the dashboard after profile/identity wipes.
      final resolved = resolveUpdatedSinceForSync(
        localDeliveryRowCount: 0,
        storedLastSyncTimeMs: 1_700_000_000_000,
      );
      expect(resolved, isNull);
    });

    test('empty DB + null clock → null (full sweep)', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 0,
          storedLastSyncTimeMs: null,
        ),
        isNull,
      );
    });

    test('empty DB + zero clock → null (full sweep)', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 0,
          storedLastSyncTimeMs: 0,
        ),
        isNull,
      );
    });

    test('has rows + positive clock → keep clock (delta allowed)', () {
      const clock = 1_700_000_000_000;
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 42,
          storedLastSyncTimeMs: clock,
        ),
        clock,
      );
    });

    test('has rows + null/zero clock → full sweep', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 10,
          storedLastSyncTimeMs: null,
        ),
        isNull,
      );
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 10,
          storedLastSyncTimeMs: 0,
        ),
        isNull,
      );
    });
  });

  group('mustResetSyncClockAfterLocalWipe', () {
    test('true after wipe leaves zero rows', () {
      expect(
        mustResetSyncClockAfterLocalWipe(localDeliveryRowCountAfterWipe: 0),
        isTrue,
      );
    });
  });

  group('initialGateRequiresFullReseed', () {
    test('post-login gate always full-reseeds (never delta-only)', () {
      expect(initialGateRequiresFullReseed(), isTrue);
    });
  });
}
