<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/core/services/app_config_service.dart
    lib/core/services/app_version_service.dart
    lib/core/services/developer_access_service.dart
    lib/core/services/error_log_service.dart
    lib/core/services/location_ping_service.dart
    lib/core/services/profile_service.dart
    lib/core/services/report_service.dart
    lib/core/services/review_prompt_service.dart
    lib/core/services/runtime_environment_service.dart
    lib/core/services/version_check_service.dart

  Time-enforcement services are documented separately:
    lib/core/services/time_validation_service.dart  →  docs/time-enforcement.md
    lib/core/services/platform_settings.dart        →  docs/time-enforcement.md

  Update this document whenever you change any of the files listed above.
  Each of those files carries a header comment: "DOCS: docs/core/services.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Core — Services

Singleton or stateless service classes that perform a focused task.

## Files

| File                         | Purpose                                                                   |
| ---------------------------- | ------------------------------------------------------------------------- |
| `app_config_service.dart`    | Cache-first remote config (retention, feature flags) from `GET /app-config` |
| `app_version_service.dart`   | Reads app version from platform metadata once at boot                     |
| `developer_access_service.dart` | Verifies the developer-mode password against the server                |
| `error_log_service.dart`     | Writes to `error_logs` table; used across the app for error capture       |
| `location_ping_service.dart` | Periodically POSTs the courier's GPS coordinates to the server            |
| `profile_service.dart`       | Fetches and updates courier profile from/to the server                    |
| `report_service.dart`        | Submits bug/issue reports to the server                                   |
| `review_prompt_service.dart` | Decides when to show the in-app review prompt                             |
| `runtime_environment_service.dart` | Persists and exposes runtime Production/Developer mode base URL        |
| `update_service.dart`        | Fetches the version manifest and opens the store listing for updates      |
| `version_check_service.dart` | Compares app version to server's minimum supported version (legacy/store) |

---

## `app_config_service.dart`

- Cache-first access to `GET /app-config` — retention policy and feature flags managed via the web admin's Mobile Content dashboard (App Configuration tab).
- `current()` — in-memory (already fetched this session) → SharedPreferences cache → hardcoded `ConfigData()` defaults. Never makes a network call.
- `refresh()` — fetches from the network, updates the cache and in-memory value on success; silently keeps whatever was already cached on any failure (background plumbing, not user-facing content).
- Wired via `appConfigProvider` (see [providers.md](providers.md)) — `load()` calls `refresh()` once per login from `InitialSyncScreen`, then pushes `enable_global_search` into `app_header_bar.dart` and `secure_screenshots` into `SecureViewManager`.

---

## `developer_access_service.dart`

- `verify(password)` — `POST /developer-mode/verify`. Returns `true`/`false` for a definitive server answer, or `null` if the check couldn't complete (offline/server error) — callers own the offline-fallback decision.
- Replaces comparing against the local `kDeveloperPassword` dart-define: the password now lives server-side (`MobileDeveloperAccess` in the web admin) and can be rotated from the Mobile Content dashboard's Developer Access tab without an app release. The server never returns the password or its hash.
- Wired into `profile_screen.dart`'s `_verifyDeveloperPassword()`: tries the server first when online, falls back to comparing against `kDeveloperPassword` when offline or on any server error (so the flow still works without connectivity) — same fallback shape as the rest of the cache-first services.

---

## `app_version_service.dart`

- `init()` called once in `main.dart`.
- Stores the version string in a static field — no repeated platform calls.
- Consumed by `DeviceInfoService` and bug-report payloads.

---

## `error_log_service.dart`

Thin wrapper around `ErrorLogDao.insert()`.

```dart
ErrorLogService.log(tag: 'SyncManager', message: 'Upload failed', error: e);
```

Call this wherever a catch block needs to record something reviewable in the error-log screen. Do not call `ErrorLogDao` directly from features.

---

## `location_ping_service.dart`

- Started by `app.dart` after authentication.
- Pings `PUT /couriers/{id}/location` with `{ lat, lng, accuracy }` on a fixed interval.
- Stops automatically when the user logs out or the app goes to background.
- Uses `Geolocator` stream — does **not** re-request permission; assumes `locationProvider` is `granted`.

---

## `profile_service.dart`

- `fetchProfile()` — `GET /me` (full courier including `profile_picture_url`).
- `updateProfile(payload)` — `PATCH /me`.
- `uploadProfileMedia(bytes, filename)` — multipart `POST /me/media` with `type=profile_picture` (10MB + extension checks). **Not** the delivery S3 `uploadMedia` path.
- `profileCacheTtl` / `markFetchedNow` / `isCacheFresh` — 10‑minute local-first refresh clock for Profile tab.
- Used by `ProfileScreen`, `ProfileEditScreen`, and login (marks cache fresh after login payload).

---

## `report_service.dart`

- `submit(BugReportPayload)` — POST to the report endpoint.
- Called from `ReportIssueScreen`.
- Diagnostic attachments preserve each stored log entry's detail and barcode alongside its message, level, context, and timestamp.

---

## `review_prompt_service.dart`

- Tracks successful delivery count in `SharedPreferences`.
- Triggers `in_app_review` after a threshold (e.g. every 10 successful deliveries).
- Does nothing if the platform does not support in-app review.

---

## `runtime_environment_service.dart`

- Loads `AppKeys.developerMode` from `SharedPreferences` during app startup.
- `activeApiBaseUrl` currently always returns the single `apiBaseUrl` constant (from `API_BASE_URL`) regardless of mode — there is no separate prod/demo URL switch today.
- Persists mode switches so the selection survives app restarts; toggling mode does propagate to `SecureViewManager`'s developer-mode screenshot bypass.

---

## `update_service.dart`

The core engine for the [Update System](file:///docs/core/update-system.md).

- `checkForUpdate()`: Fetches `mobile-version.json` and parses into `UpdateInfo`.
- `launchStoreListing()`: Opens the Play Store listing (Android, when `kIsPlayStoreDistribution`) or the App Store URL (iOS).
- No longer downloads or installs an APK directly — that mechanism was removed because it required `android.permission.REQUEST_INSTALL_PACKAGES`, which conflicts with Play Store distribution. See `docs/core/update-system.md`.

---

## `version_check_service.dart`

- `check()` — GET `/app/version`.
- Compares server `min_version` with `AppVersionService.version`.
- If behind: shows a non-dismissible update banner on dashboard.
- **Note**: This is largely superseded by the newer `UpdateService`.
