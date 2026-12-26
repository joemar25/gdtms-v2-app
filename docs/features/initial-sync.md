<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/features/initial_sync/initial_sync_screen.dart
    lib/features/initial_sync/widgets/sync_ai_visuals.dart
    lib/core/sync/initial_bootstrap_service.dart

  Update this document whenever you change those files.
  Header on sources: "DOCS: docs/features/initial-sync.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Feature — Initial Sync

## Files

| File | Role |
|------|------|
| `lib/features/initial_sync/initial_sync_screen.dart` | Route `/initial-sync` — UI gate + retry |
| `lib/features/initial_sync/widgets/sync_ai_visuals.dart` | Orb, phase rail, status stream |
| `lib/core/sync/initial_bootstrap_service.dart` | **Orchestration** — profile + full delivery sync |

---

## Purpose

Shown after first login (or when local data must be reseeded). **Hard gate:** the courier cannot reach the dashboard until bootstrap succeeds.

Ready means:

1. **Profile** — successful `GET /me` applied via `updateCourierProfile` (branch, names, photo) without changing courier `id`
2. **Deliveries** — always **wipe + full status sweep** (`clearAndSyncFromApiWithProgress`: FOR_DELIVERY, FAILED_DELIVERY, MISROUTED, DELIVERED + bagsakan). Never delta-only on this gate.
3. `needsFullResync` cleared to `false` after success
4. Only then: success UI → countdown → `markInitialSyncCompleted()` → `/dashboard`

On failure: error + **Try again** (does **not** mark initial sync complete).

### Empty-DB recovery (continuous / pull-to-refresh)

If `local_deliveries` is empty but `last_sync_time` is still non-zero, **delta cannot refill the table**.  
`DeliveryBootstrapService._resolvedUpdatedSince` forces a **full status sweep**. Wipe paths also `setLastSyncTime(0)`.

---

## Flow

```
Mount
  → InitialBootstrapService.run
       1. Loading your profile…  (GET /me)
       2. clear + FULL download of all delivery statuses
       3. Almost done…
  → success?
       yes → orb success → “Start delivering (3…2…1)” → mark complete → dashboard
       no  → “Setup incomplete” + Try again (stay on /initial-sync)
```

### Removed (by design)

- `Future.any([forDeliveryReady, syncFuture])` early continue — incomplete Home.
- Delta-only path on the post-login gate — empty DB + stale lastSyncTime trap.

## Visual language (≠ splash)

| Splash | Initial sync |
|--------|----------------|
| Brand logo + feature chips | Orbital loader + step rail |
| Marketing tagline | Plain courier progress lines |

Phases: **Start → Load → Sort → Done** (progress strings map via `syncPhaseFromProgress`, including “profile” / “branch”).

## Tests (regression — do not weaken)

| File | Covers |
|------|--------|
| `test/core/regression/onboarding_sync_regression_test.dart` | **Master suite**: identity wipe, empty-DB delta trap, hard gate, permissions auto-exit, branch completeness |
| `test/core/sync/sync_clock_policy_test.dart` | `resolveUpdatedSinceForSync` pure policy |
| `test/core/sync/initial_bootstrap_service_test.dart` | Bootstrap orchestration + hooks |
| `test/core/services/profile_service_identity_test.dart` | Login / applyProfileUpdate identity |
| `test/features/permissions/permissions_gate_test.dart` | Auto-advance routes |

```bash
flutter test test/core/regression/ test/core/sync/ test/core/services/profile_service_identity_test.dart test/features/permissions/
```

## Notes

- Bootstrap service is independent of paint code.
- Reduced motion freezes orb spin; success path still completes the completer.
- DEBUG chip can still open `/initial-sync` for preview via dev tools.
