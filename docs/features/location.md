<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/features/location/location_required_screen.dart

  Update this document whenever you change this file.
  This file carries a header comment: "DOCS: docs/features/location.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Feature — Location Required

## File

`lib/features/location/location_required_screen.dart` — Route: `/location-required`

---

## Purpose

Blocking screen shown when the courier has not granted location permission. The app requires GPS to function (for location pings and delivery geo-tagging).

## Flow

1. Router redirects here when `locationProvider` state is `denied`.
2. Screen explains why location is needed.
3. "Grant Permission" button calls `Geolocator.requestPermission()`.
4. On grant: `LocationNotifier` transitions to `granted` → router redirects to the intended destination.
5. On permanent denial: shows "Open Settings" button → `Geolocator.openAppSettings()`.

## Notes

- Unified permissions gate is `PermissionsRequiredScreen` (`/permissions-required`) — location + camera + notifications.
- **Auto-advance:** when all three are ready, `nextRouteAfterPermissions` returns `/initial-sync` or `/dashboard`. Router always redirects (even with DEBUG tools). Screen also `context.go`s via `ref.listen` so the UI never sticks after the last grant.
- DEBUG preview can *open* `/permissions-required` without forcing other routes onto it, but **cannot stay** once all permissions are granted.
- Pure rules live in `lib/features/permissions/permissions_gate.dart` (unit-tested).
