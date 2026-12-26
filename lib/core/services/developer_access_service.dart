// DOCS: docs/development-standards.md
// DOCS: docs/core/services.md — update that file when you edit this one.

// =============================================================================
// developer_access_service.dart
// =============================================================================
//
// Purpose:
//   Verifies the developer-mode unlock password against
//   POST /api/mbl/developer-mode/verify instead of comparing locally against
//   the `PASSWORD` dart-define. The server never returns the password/hash —
//   only a pass/fail boolean — so the secret is no longer shipped inside the
//   app binary and can be rotated from the web admin's Mobile Content
//   dashboard (Developer Access tab) without an app release.
//
//   Not wired into profile_screen.dart yet — that screen still uses
//   kDeveloperPassword locally. Swap its `_promptDeveloperPassword` check to
//   call `verify()` here once ready.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';

class DeveloperAccessService {
  DeveloperAccessService(this._api);

  final ApiClient _api;

  /// Returns `true`/`false` for a definitive pass/fail from the server, or
  /// `null` if the check couldn't be completed (offline, server error) —
  /// callers should decide their own offline fallback rather than this
  /// service silently treating a network failure as "valid".
  Future<bool?> verify(String password) async {
    final result = await _api.post<Map<String, dynamic>>(
      '/developer-mode/verify',
      data: {'password': password},
      parser: parseApiMap,
    );

    if (result is! ApiSuccess<Map<String, dynamic>>) return null;

    try {
      final body = mapFromKey(result.data, 'data');
      return body['valid'] == true;
    } catch (_) {
      return null;
    }
  }
}

final developerAccessServiceProvider = Provider<DeveloperAccessService>((ref) {
  return DeveloperAccessService(ref.watch(apiClientProvider));
});
