import 'package:flutter_test/flutter_test.dart';

import 'package:fsi_courier_app/core/sync/sync_clock_policy.dart';

/// Thin alias suite — full cases live in sync_clock_policy_test.dart and
/// onboarding_sync_regression_test.dart. Kept so existing CI filters that
/// target this filename still pass.
void main() {
  group('empty local DB forces full status sweep', () {
    test('delta is unsafe when localRows==0 and lastSyncTime>0', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 0,
          storedLastSyncTimeMs: 1_700_000_000_000,
        ),
        isNull,
      );
    });

    test('delta is fine when local has rows and lastSyncTime>0', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 12,
          storedLastSyncTimeMs: 1_700_000_000_000,
        ),
        1_700_000_000_000,
      );
    });

    test('full sweep when lastSyncTime is null or zero', () {
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 5,
          storedLastSyncTimeMs: null,
        ),
        isNull,
      );
      expect(
        resolveUpdatedSinceForSync(
          localDeliveryRowCount: 5,
          storedLastSyncTimeMs: 0,
        ),
        isNull,
      );
    });
  });
}
