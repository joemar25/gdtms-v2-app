<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/features/profile/profile_screen.dart
    lib/features/profile/profile_edit_screen.dart
    lib/core/services/profile_service.dart

  Update this document whenever you change any of those files.
  Each of those files carries a header comment: "DOCS: docs/features/profile.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Feature — Profile

## Files

| File | Route | Purpose |
|------|-------|---------|
| `profile_screen.dart` | `/profile` | View profile, preferences, storage info, logout |
| `profile_edit_screen.dart` | `/profile/edit` | Edit courier details + upload profile picture |
| `profile_service.dart` | — | `GET/PATCH /me`, multipart `POST /me/media`, cache helpers |

## Screenshots

**Allowed** on Profile and profile edit for courier support (no `SecureView` wrap).
Recipient PII is not shown here; delivery account-detail sheets remain protected.

---

## Local-first profile (production)

Courier profile is **persisted in secure storage** (`AuthStorage.setCourier` / `getCourier`) at login and after every successful edit. The UI always reads from `authProvider.courier` — so opening Profile **does not depend** on a network call.

| Event | What happens |
|-------|----------------|
| Login | Server user+courier merged → secure storage. Login has **`branch_id` only** (no nested `branch`). Cache is **not** marked fresh so Profile will call `GET /me` for `branch.branch_name`. |
| Cold start | `AuthNotifier.initialize()` reloads courier from secure storage |
| Open Profile tab | Shows local courier immediately. `GET /me` if **missing**, **incomplete** (no branch name), **stale** (> 10 min), or **pull-to-refresh** |
| Offline | Never clears local; skips network; edit entry points hidden |
| Successful edit | PATCH response **merged** onto previous courier (keeps `branch`) → secure storage; cache clock reset |

### Why BRANCH showed “-”

Login response shape:

```json
"courier": { "id": 543, "courier_code": "…", "branch_id": 5 }
```

`GET /me` shape:

```json
"branch": { "id": 5, "branch_name": "QUEZON CITY BRANCH", "branch_code": "QC001" }
```

UI reads `branch.branch_name` via `ProfileService.branchDisplayName`. If we treated login as a full profile cache hit, `GET /me` never ran and BRANCH stayed `-`.

### Sync identity (critical)

- Session **`id` must always be the courier id** (login `courier.id`), never the user table id.
- Profile refresh uses `AuthNotifier.updateCourierProfile` → `ProfileService.applyProfileUpdate`, which **never overwrites** `id` / `courier_code` / `courier_type`.
- Full replace via `setAuthenticated` is for **login only** (also sets `lastCourierId`).
- If `courier['id']` diverges from `lastCourierId`, `initialize()` wipes local deliveries + sync queue — profile must never cause that.

Silent background refresh failures do **not** toast (avoids spam when flaky). Pull-to-refresh re-tries.

---

## `profile_screen.dart`

### Sections

- **Profile info**: avatar, name, email; courier code when debug chrome on.
- **Edit profile entry points** (production; **online only** — two cues, not three):
  1. **Avatar + camera badge** — quick visual cue (WhatsApp / Instagram style); opens full edit
  2. **Account → Edit Profile** — labeled primary entry for name/email/photo
  - **No hero pencil** — it duplicated the list row
  - Hidden when offline / API unreachable
- **Available Storage** tile: free GB from `DeviceInfoService.getFreeStorageGb()`.
- **`_StorageBanner`**: free storage below `kStorageWarningGb` (2 GB).
- **Preferences**: compact mode, New Feel dashboard, theme, sync retention (debug chrome).
- **Logout** → `AuthNotifier.logout()`.

### Notes

- Storage tile: see `docs/core/device.md`.
- Profile load: `_loadProfile(force:)` + `ProfileService.profileCacheTtl` (10 minutes).

---

## `profile_edit_screen.dart`

### Availability

Always available for authenticated couriers (`kEnableProfileEdit = true`). Not hidden by dart-define.

### Fields

- **Profile picture** — gallery pick (max 1024px, quality 85), client max 10MB, types jpg/jpeg/png/webp.
- Username, first / middle / last name, email.
- Online-only save (no offline queue).

### Save flow (production handlers)

1. Connectivity check (`connectionStatusProvider`) — block if offline / API unreachable.
2. Validate form.
3. If new photo: `ProfileService.uploadProfileMedia` → multipart **`POST /me/media`** (`type=profile_picture`). **Abort entire save** on upload failure (no partial “text saved, photo not”).
4. `ProfileService.updateProfile` → **`PATCH /me`** with fields (+ `profile_picture_url` when photo uploaded).
5. On success: merge picture URL if PATCH body omitted it → `setAuthenticated` (secure storage) → `ProfileService.markFetchedNow()` → pop.

Does **not** use delivery S3 `uploadMedia` (SigV4 / barcode) — that path is for POD photos only.

---

## `profile_service.dart`

| API | Method |
|-----|--------|
| `GET /me` | `fetchProfile` |
| `PATCH /me` | `updateProfile` |
| `POST /me/media` (multipart) | `uploadProfileMedia` |
| Cache TTL / clock | `profileCacheTtl`, `markFetchedNow`, `isCacheFresh` |
