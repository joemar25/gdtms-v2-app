// DOCS: docs/development-standards.md
// DOCS: docs/features/location.md — update that file when you edit this one.

// Pure navigation rules for the permissions gate.
// Used by the router and PermissionsRequiredScreen so "all granted → leave"
// is one tested contract (not duplicated logic that drifts).

/// Destination after location + camera + notifications are ready.
///
/// # REGRESSION: stuck on permissions with DEBUG tools
/// When `debugToolsProvider` was true, `/permissions-required` was treated as
/// a "dev preview" route and the router **never auto-exited** after all three
/// permissions were granted. Couriers (and debug builds) stayed on the gate.
///
/// Rule: auto-exit when ready is **unconditional**. DEBUG may open the gate
/// for UI preview, but cannot pin the user there once all grants succeed.
///
/// Returns `null` when the courier must stay on `/permissions-required`.
String? nextRouteAfterPermissions({
  required bool locationReady,
  required bool permissionsReady,
  required bool initialSyncCompleted,
}) {
  if (!locationReady || !permissionsReady) return null;
  if (!initialSyncCompleted) return '/initial-sync';
  return '/dashboard';
}

/// Whether the global router should force unauthenticated/non-ready users
/// onto `/permissions-required`.
///
/// Dev-preview routes may skip the force-in, but **auto-exit when ready**
/// always uses [nextRouteAfterPermissions] (even with DEBUG tools on).
bool shouldForcePermissionsGate({
  required bool allReady,
  required bool isDevPreviewRoute,
  required String path,
}) {
  if (allReady) return false;
  if (isDevPreviewRoute) return false;
  if (path == '/splash' ||
      path == '/update' ||
      path == '/terms' ||
      path == '/privacy') {
    return false;
  }
  return path != '/permissions-required';
}
