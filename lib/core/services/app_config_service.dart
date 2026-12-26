// DOCS: docs/development-standards.md
// DOCS: docs/core/services.md — update that file when you edit this one.

// =============================================================================
// app_config_service.dart
// =============================================================================
//
// Purpose:
//   Cache-first access to GET /api/mbl/app-config — limits, retention policy,
//   and feature flags managed via the web admin's Mobile Content dashboard
//   (App Configuration tab). Follows the same idiom as the Privacy Policy and
//   Terms screens: read the SharedPreferences cache (or the hardcoded
//   ConfigData defaults if nothing is cached yet) for an instant, always-
//   available value, then refresh from the network in the background.
//
//   Not wired to a fetch trigger yet — see docs/core/services.md for the
//   planned hook point (once-per-login, alongside delivery bootstrap).
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/models/api/app_config.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';

const _kAppConfigCacheKey = 'app_config_cache_v1';

class AppConfigService {
  AppConfigService(this._api);

  final ApiClient _api;

  ConfigData? _inMemory;

  /// Returns the best currently-known config without making a network call:
  /// in-memory (already fetched this session) → SharedPreferences cache →
  /// hardcoded [ConfigData] defaults (matching today's `constants.dart`
  /// values, so first-run/offline behavior is unchanged).
  Future<ConfigData> current() async {
    if (_inMemory case final cached?) return cached;

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kAppConfigCacheKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return _inMemory = ConfigData.fromJson(decoded);
      } catch (_) {
        // Corrupt cache entry — fall through to hardcoded defaults.
      }
    }

    return ConfigData();
  }

  /// Fetches the latest config from the server and updates the cache on
  /// success. Silently keeps whatever was already cached/hardcoded on any
  /// failure — this is background plumbing, not user-facing content, so no
  /// error state is surfaced.
  Future<ConfigData> refresh() async {
    final result = await _api.get<Map<String, dynamic>>(
      '/app-config',
      parser: parseApiMap,
    );

    if (result is! ApiSuccess<Map<String, dynamic>>) {
      return current();
    }

    try {
      final body = mapFromKey(result.data, 'data');
      final fresh = ConfigData.fromJson(body);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kAppConfigCacheKey, jsonEncode(fresh.toJson()));

      return _inMemory = fresh;
    } catch (_) {
      return current();
    }
  }
}

final appConfigServiceProvider = Provider<AppConfigService>((ref) {
  return AppConfigService(ref.watch(apiClientProvider));
});
