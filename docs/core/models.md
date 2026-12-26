<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/core/models/bug_report_payload.dart
    lib/core/models/delivery_status.dart
    lib/core/models/local_delivery.dart
    lib/core/models/photo_entry.dart
    lib/core/models/sync_operation.dart

  Update this document whenever you change any of those files.
  Each of those files carries a header comment: "DOCS: docs/core/models.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Core — Models

Data models used across the app.

## Files

| File                      | Model                                       | Purpose                                                |
| ------------------------- | ------------------------------------------- | ------------------------------------------------------ |
| `delivery_status.dart`    | `DeliveryStatus`, `RtsVerificationStatus`   | Single source of truth for all delivery status values  |
| `local_delivery.dart`     | `LocalDelivery`                             | A delivery record stored in SQLite                     |
| `sync_operation.dart`     | `SyncOperation`                             | One sync attempt row from `sync_operations` table      |
| `photo_entry.dart`        | `PhotoEntry`                                | A photo attachment (path + type) for a delivery update |
| `bug_report_payload.dart` | `BugReportPayload`                          | Payload sent when a courier reports an issue           |

---

## `DeliveryStatus`

Single source of truth for all delivery status values. Always use `fromString()` to parse
API/SQLite values and `toApiString()` / `toDbString()` to serialise back. Never compare
raw strings against status values in app code — use the enum.

| Enum value       | API string       | Display label   | Notes                                                   |
| ---------------- | ---------------- | --------------- | ------------------------------------------------------- |
| `pending`        | `PENDING`        | Pending         | Also parsed from `FOR_DELIVERY`                         |
| `delivered`      | `DELIVERED`      | Delivered       |                                                         |
| `failedDelivery` | `FAILED_DELIVERY` | Failed Delivery | Previously `RTS` before v3.0. Legacy `OSA` is also parsed into this value |
| `misrouted`      | `MISROUTED`      | Misrouted       | Package misrouted and being resent. Replaces the removed `osa` enum |
| `unknown`        | *(empty string)* | —               | Fallback for any unrecognised API value                 |

Any status string not in this table (`DISPATCHED`, `FAILED_ATTEMPT`, `ROLL-BACK`, `LOST`,
`UNDELIVERED`) is mapped to `unknown` and is not actionable by the courier.

### `RtsVerificationStatus`

Tracks the FSI site team's review of a returned (`failedDelivery`) parcel after the
courier hands it back. Stored in SQLite as `rts_verification_status`.

| Enum value        | DB string           | Notes                                |
| ----------------- | ------------------- | ------------------------------------ |
| `unvalidated`     | `unvalidated`       | Default — site team not yet reviewed |
| `verifiedWithPay` | `verified_with_pay` | Return confirmed, courier gets paid  |
| `verifiedNoPay`   | `verified_no_pay`   | Return confirmed, no courier payment |

---

## `LocalDelivery`

Maps to the `local_deliveries` SQLite table. Key fields:

| Field                                    | Notes                                                                          |
| ---------------------------------------- | ------------------------------------------------------------------------------ |
| `barcode`                                | Primary key                                                                    |
| `trackingNumber`                         | Human-readable reference (previously `job_order`)                              |
| `recipientName`, `deliveryAddress`       | Display fields                                                                 |
| `deliveryStatus`                         | Raw API string stored as-is (e.g. `FAILED_DELIVERY`, `DELIVERED`). Parse via `DeliveryStatus.fromString()` |
| `statusEnum`                             | Computed getter — returns the `DeliveryStatus` enum for `deliveryStatus`       |
| `mailType`                               | Package category (previously `product`)                                        |
| `dispatchCode`                           | Reference to the dispatch manifest                                             |
| `updatedAt`                              | Timestamp of last server-known update                                          |
| `serverUpdatedAt`                        | Raw server timestamp (ms)                                                      |
| `syncStatus`                             | `clean`, `dirty`, or `conflict`                                                |
| `isArchived`                             | Boolean — if true, record is hidden from active list                           |
| `rtsVerificationStatus`                  | Raw DB string. Parse via `RtsVerificationStatus.fromString()`                  |
| `rtsVerifEnum`                           | Computed getter — returns the `RtsVerificationStatus` enum                     |

`LocalDeliveryDao` handles all reads/writes. Do not query the table directly from screens.

---

## `SyncOperation`

Maps to `sync_operations` table. Key fields:

| Field                   | Notes                                                   |
| ----------------------- | ------------------------------------------------------- |
| `id`                    | Auto-increment                                          |
| `barcode`               | Delivery this operation belongs to                      |
| `status`                | `pending`, `processing`, `synced`, `failed`, `conflict` |
| `error`                 | Server error message on failure                         |
| `createdAt`, `syncedAt` | Timestamps                                              |

Any row with status `pending`, `processing`, `failed`, or `conflict` counts as an **active sync lock** on that barcode.

---

## `PhotoEntry`

Transient model — not stored in SQLite directly. Used to pass photo data through the delivery update flow.

| Field    | Notes                                                |
| -------- | ---------------------------------------------------- |
| `path`   | Local file path after capture/pick                   |
| `type`   | `pod`, `selfie`, `signature`, `mailpack`, `other`    |
| `base64` | Populated when queuing offline; cleared after upload |

---

## `BugReportPayload`

Sent to the report-issue endpoint. Includes:

- `description` — free-text from the courier.
- `deviceInfo` — OS version, app version, free storage.
- `deliveryBarcode` — optional, if the issue is delivery-specific.
- Each `BugReportLog` serializes optional `detail` and `barcode` values, preserving diagnostic context from the local error log. Its `created_at` timestamp is in milliseconds.
