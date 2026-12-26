<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/core/sync/sync_manager.dart
    lib/core/sync/sync_write_coordinator.dart
    lib/core/sync/delivery_bootstrap_service.dart
    lib/core/sync/workmanager_setup.dart

  Update this document whenever you change any of those files.
  Each of those files carries a header comment: "DOCS: docs/core/sync.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Core — Sync

> **Architecture hub:** [../architecture/README.md](../architecture/README.md)  
> **System map:** [../architecture/system-map.md](../architecture/system-map.md)  
> **Accuracy (Rules 1–4):** [../architecture/accuracy-and-scale.md](../architecture/accuracy-and-scale.md)

## Files

| File | Role |
|------|------|
| `lib/core/sync/sync_manager.dart` | Processes offline queue; coalesced `requestFlush` (A8) |
| `lib/core/sync/sync_write_coordinator.dart` | Shared post-write queue kick + list refresh (A2) |
| `lib/core/sync/delivery_bootstrap_service.dart` | Pull + reconcile `local_deliveries` (Rules 1–4) |
| `lib/core/sync/sync_upsert_policy.dart` | Pure P5/P1 helpers (unit-tested; used by DAO + bootstrap) |
| `lib/core/sync/workmanager_setup.dart` | Registers WorkManager (Android) / BGTaskScheduler (iOS) background tasks |

---

## `sync_manager.dart`

`SyncManagerNotifier` is a `Notifier` exposed via `syncManagerProvider`.

### Sync flow (per queued item)

1. Read next `pending` row from `delivery_update_queue`.
2. Mark row as `processing` in `sync_operations`.
3. Upload any `_pending_media` images (base64 → multipart or S3 PUT).
4. **Guard**: if **any** media upload fails, do not mark the sync as success — leave as `failed`.
5. PATCH `/deliveries/{barcode}` with the update payload + uploaded media URLs.
6. On HTTP 2xx with a matching durable `sync_receipt`: mark `sync_operations` as `synced` and reconcile the authoritative delivery. The receipt must match the operation ID and barcode, contain a timeline ID, and identify `applied` or `voided`. A missing receipt remains failed.
7. On failure: mark as `failed`, store error message.

### Key rule

Never mark a delivery sync as complete until every captured media file has uploaded and the server acknowledges the event. Successful upload URLs are persisted in `_uploaded_media` so retries keep the same request payload. The guard is in `sync_manager.dart` — do not remove it.

### Coalesced flush (`requestFlush`) — A8

Preferred entry point for kicking the offline queue:

```dart
await ref.read(syncManagerProvider.notifier).requestFlush(
  reason: 'submit_delivery', // diagnostic label
  awaitIdle: false,          // UI: start/join and return
);
await ref.read(syncManagerProvider.notifier).requestFlush(
  reason: 'auto_sync_full',
  awaitIdle: true,           // auto-sync / Sync screen: wait until drained
);
```

- Concurrent callers share one in-flight run.
- Extra kicks set a re-run flag so items enqueued mid-pass are not stranded.
- **Offline / API unreachable:** new flushes are skipped when
  `isOnlineProvider` is false (network down **or** API unreachable). In-flight
  passes finish; further re-runs abort if the API drops mid-loop. Queued work
  waits until online again (reconnect / login skip the 30s auto-sync debounce).
- `processQueue()` routes through `requestFlush` (same online gate).

### Write side effects (`sync_write_coordinator.dart`) — A2

After feature screens persist local work (queue insert, DAO update), use:

```dart
await ref.read(syncWriteCoordinatorProvider).completeWrite(
  reason: 'submit_delivery',
  awaitIdle: false,       // true when UI must wait for server remap
  kickQueue: true,        // skipped automatically when offline
  refreshDeliveries: true,
);
```

Do not hand-roll `processQueue()` + `deliveryRefreshProvider.increment()` pairs in new code.

### Triggering sync

- Auto: `app.dart` `_AutoSyncListener` → `requestFlush(reason: auto_sync_full, awaitIdle: true)` then bootstrap pull.
- Feature writes: `syncWriteCoordinatorProvider.completeWrite`.
- Manual: Sync screen / Sync Now overlay → `requestFlush`.
- Background: `BackgroundSyncSetup` via WorkManager / BGTaskScheduler.

---

## `delivery_bootstrap_service.dart`

Seeds / reconciles `local_deliveries` from the server for **this courier’s scope**.

- Called from auto-sync after queue flush (`app.dart` `_runFullSync`), initial sync, and related online paths.
- Pull is **aborted** if `isOnlineProvider` becomes false after the flush (API dropped mid-cycle).
- Fetches assigned deliveries (status sweeps / delta) and upserts into SQLite.
- **Does not blindly overwrite** rows with in-flight queue work — see Rules 1–4.

### Performance (P1 / P2 / P5)

| Knob | Value / behavior |
| ---- | ---------------- |
| `kSyncPerPage` | **150** (was 50) — fewer list RTTs |
| Status sweeps | **Parallel** (`Future.wait` on 4 statuses) |
| Pages within status | Page 1 serial, then concurrency **3** |
| Unchanged rows | Skip SQLite write when `data_checksum` matches (not dirty) |
| Phase-2 cleanup | Still after **all** statuses complete (Rule 4 safe) |

### Reconciliation Rules 1–4 (summary)

Full text: [../architecture/accuracy-and-scale.md](../architecture/accuracy-and-scale.md) and the header of `delivery_bootstrap_service.dart`.

1. **Priority reconcile** local pending against the server first.  
2. **Never downgrade** courier local terminal status to pending.  
3. **Server wins** on terminal status changes.  
4. **Remove** local pending items gone from all server lists after full sweep.

**Do not weaken these rules** for speed (see [../architecture/sync-performance-todo.md](../architecture/sync-performance-todo.md)).

---

## `workmanager_setup.dart`

Registers one repeating background task:

- **Android**: WorkManager periodic task, minimum 15-minute interval (OS enforced).
- **iOS**: BGTaskScheduler task registered in `AppDelegate.swift`.

Runs bootstrap-style pull when the device has network (WorkManager constraint). Foreground auto-sync remains the primary path for push-before-pull.

---

## Related

| Doc | Why |
| --- | --- |
| [../architecture/system-map.md](../architecture/system-map.md) | End-to-end diagram |
| [../architecture/accuracy-and-scale.md](../architecture/accuracy-and-scale.md) | Accuracy + scale contract |
| [../architecture/ops-runbook.md](../architecture/ops-runbook.md) | Support: never lose updates |
| [../architecture/coupling-todo.md](../architecture/coupling-todo.md) | Coupling plan status |
| [../entry-points.md](../entry-points.md) | Auto-sync triggers |
| [../core/providers.md](../core/providers.md) | Online gate + refresh |
| [../features/sync-history.md](../features/sync-history.md) | Sync UI |

### Durable receipts and conflict history

Individual delivery PATCH requests send the permanent queue ID in `X-Request-ID`
and `X-Sync-Receipt: required`. Deploy the web receipt migration and API before
releasing this mobile version. Group operations retain their existing contract.

The server stores each accepted receipt and timeline event atomically. A newer
web update, immutable outcome, same-status event, or exhausted attempt is retained
as a voided mobile event without changing the active web outcome. Replays return
the original receipt and current delivery data. Validation and authorization
errors remain unresolved; delivery conflicts cannot be dismissed as synced.

Five-item batches continue within the existing bounded flush loop. Backoff and
the ten-attempt automatic limit remain; online manual retry resets the attempt
count and timestamp without replacing operation IDs. On first foreground database
open, interrupted `processing` rows return to `pending`. The WorkManager isolate
skips this recovery so it cannot reset a live foreground flush.

On foreground database open, retained legacy UPDATE_STATUS entries marked synced
with a `Resolved:` message return to pending for acknowledgement. Their IDs and
payloads are preserved. Already-cleared payloads or media cannot be reconstructed;
missing proof remains actionable. This requeues local evidence and does not rewrite
production history. No deployment is performed by this change.

A Bagsakan submit whose source operation was acknowledged as voided stays in conflict for web review. It cannot propagate a different authoritative source status to the remaining group deliveries. Receipt metadata is retained in the local operation payload. The group keeps its review flag even after the source history expires.

### Supporting couriers on older app releases

Receipt handling is explicitly opt-in through `X-Sync-Receipt: required`.
`X-Request-ID` alone stays on the original legacy handler, including its response
codes, existing cache keys, and 24-hour duplicate response. This lets an old app
retry with reuploaded photo URLs without entering strict payload-hash validation.
Old clients also work before the receipt table is installed. The new client must
still receive both the migration and receipt-capable API before release.

Old releases keep their existing retry behavior; they do not gain durable receipt
or voided-conflict archival guarantees from this compatibility route. Do not force
an immediate app update or clear caches during a mixed-version rollout. Upgrade
couriers gradually; retained local rejections are recovered by the new app.
