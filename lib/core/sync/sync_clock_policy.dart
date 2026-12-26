// DOCS: docs/development-standards.md
// DOCS: docs/core/sync.md — update when this file changes.
// DOCS: docs/features/initial-sync.md

/// Sync clock / full-vs-delta policy (pure, fully unit-tested).
///
/// # REGRESSION: empty local DB + non-zero lastSyncTime
///
/// ## What broke production UX
/// After a wipe (identity change, clear-and-sync, failed seed), the app could
/// leave `last_sync_time` non-zero while `local_deliveries` was empty. The
/// next bootstrap then chose **delta** sync ("only changes since last time").
/// Delta returns little/nothing when nothing changed server-side → Home stays
/// at **Deliveries 0** forever while **Dispatch** (live API) still shows counts.
///
/// ## Rule
/// - Use **delta** only when we already have local rows AND lastSyncTime > 0.
/// - Otherwise force a **full status sweep** (treat clock as null).
///
/// Used by [DeliveryBootstrapService] via [resolveUpdatedSinceForSync].
library;

/// Returns the `updated_since` value bootstrap should use.
///
/// - `null` (or non-positive) → full FOR_DELIVERY / FAILED / MISROUTED / DELIVERED sweep
/// - positive ms → delta sync
///
/// [localDeliveryRowCount] is total rows in `local_deliveries` (any status).
/// [storedLastSyncTimeMs] is the value from secure storage (`last_sync_time`).
int? resolveUpdatedSinceForSync({
  required int localDeliveryRowCount,
  required int? storedLastSyncTimeMs,
}) {
  final stored = storedLastSyncTimeMs;
  // Empty table cannot be healed by delta — always full sweep.
  if (localDeliveryRowCount <= 0) {
    return null;
  }
  if (stored == null || stored <= 0) {
    return null;
  }
  return stored;
}

/// True when callers must also persist `setLastSyncTime(0)` after a wipe.
///
/// Any path that deletes all local deliveries without zeroing the clock reintroduces
/// the empty-DB trap above.
bool mustResetSyncClockAfterLocalWipe({
  required int localDeliveryRowCountAfterWipe,
}) => localDeliveryRowCountAfterWipe <= 0;

/// Whether the post-login gate should run wipe+full reseed (never delta-only).
///
/// Always true for the initial-sync screen path — production accuracy requires
/// a complete local seed before dashboard.
bool initialGateRequiresFullReseed() => true;
