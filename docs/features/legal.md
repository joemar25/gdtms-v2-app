<!--
  MAINTENANCE NOTICE
  ══════════════════════════════════════════════════════════════════════════════
  This file documents:
    lib/features/legal/terms_screen.dart
    lib/features/legal/privacy_screen.dart

  Update this document whenever you change any of those files.
  Each of those files carries a header comment: "DOCS: docs/features/legal.md"
  ══════════════════════════════════════════════════════════════════════════════
-->

# Feature — Legal

## Files

| File | Route | Purpose |
|------|-------|---------|
| `terms_screen.dart` | `/terms` | Terms & Conditions (backend-managed, fetched from API, bundled-asset offline fallback) |
| `privacy_screen.dart` | `/privacy` | Privacy Policy (backend-managed, fetched from API) |
| `user_guide_screen.dart` | `/user-guide` | User Guide (static content, bundled asset) |

---

## Notes

- `user_guide_screen.dart` loads static markdown from a bundled asset (`assets/legal/user_guide.md`) via `rootBundle.loadString` — no backend endpoint exists for it.
- `privacy_screen.dart` fetches its content from `GET /privacy-policy` (no auth required) instead of a bundled asset, so the backend/web team can edit the policy without an app release. The response is cached in SharedPreferences (`privacy_policy_cache_v1`) so the screen still renders offline after the first successful load; on a failed refresh it keeps showing the cached copy with a screen-owned stale banner, and only shows a retry error state if no cache exists yet.
- `terms_screen.dart` fetches from `GET /terms-and-conditions` the same way, cached under `terms_content_cache_v1`. Unlike Privacy Policy, it also keeps `assets/legal/terms.md` bundled as a **last-resort offline fallback** — `/terms` doubles as the app's blocking acceptance gate, so a brand-new courier's first launch must never be stranded just because there's no signal yet.
- **Re-acceptance is driven by the API's `last_updated` field**, not a hardcoded version constant: `currentTermsLastUpdated()` (most recently known `last_updated`, cache or bundled fallback) is compared against `readAcceptedTermsLastUpdated()` (what the courier last accepted) in the router's redirect guard (`app_router.dart`). If they differ, the courier is routed to `/terms` and must scroll + accept again. This means the legal team can force re-acceptance app-wide just by updating the policy on the web — no app release needed. (A one-time migration in `readAcceptedTermsLastUpdated()` maps the old `terms_accepted_version` flag forward so existing installs aren't mass-re-prompted by this change alone.)
- **`refreshTermsCache(ApiClient)`** (top-level function in `terms_screen.dart`) is the single fetch-and-cache-write step, used by two callers: `_TermsScreenState._loadContent()` (updates the screen's own UI state) and `splash_screen.dart`'s `_initialize()` (cache-write only, best-effort, not awaited — every app boot, not just when the courier happens to be on `/terms`). Without the boot-time call, `currentTermsLastUpdated()` would only ever reflect a stale cache for a courier who already accepted once and never revisits this screen, so an admin's later content edit would never actually force re-acceptance for them. See [entry-points.md](../entry-points.md).
- All three screens render their markdown with the shared `LegalMarkdownText` widget (defined in `terms_screen.dart`).
- Linked from Profile → Legal section.
