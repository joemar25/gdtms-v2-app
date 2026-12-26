// DOCS: docs/development-standards.md
// DOCS: docs/core/services.md — update that file when you edit this one.
// DOCS: docs/features/profile.md — update that file when you edit this one.

import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';

/// Profile APIs — keep separate from delivery media (S3 SigV4 path).
///
/// Profile pictures use **multipart** `POST /me/media` (backend stores to S3
/// and returns the public URL). Delivery POD photos use [ApiClient.uploadMedia].
class ProfileService {
  const ProfileService._();

  static const ProfileService instance = ProfileService._();

  /// Max upload size enforced client-side (matches API: 10MB).
  static const int maxBytes = 10 * 1024 * 1024;

  static const List<String> allowedExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
  ];

  /// How long a local courier snapshot is considered fresh before a silent
  /// `GET /me` background refresh is allowed.
  static const Duration profileCacheTtl = Duration(minutes: 10);

  /// Last successful network profile fetch/save (process lifetime).
  static DateTime? lastFetchedAt;

  /// Mark local cache as fresh (after GET /me or successful edit save).
  static void markFetchedNow() {
    lastFetchedAt = DateTime.now();
  }

  /// Whether a silent re-fetch can be skipped.
  static bool get isCacheFresh {
    final at = lastFetchedAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < profileCacheTtl;
  }

  /// Human-readable branch label from a courier map.
  ///
  /// Login only returns `branch_id`; `GET /me` returns nested
  /// `branch: { branch_name, branch_code }`. Accept both shapes (and flat keys).
  static String? branchDisplayName(Map<String, dynamic>? courier) {
    if (courier == null || courier.isEmpty) return null;

    final branch = courier['branch'];
    if (branch is Map) {
      for (final key in ['branch_name', 'name', 'branchName', 'branch_code']) {
        final v = branch[key];
        if (v != null && v.toString().trim().isNotEmpty) {
          return v.toString().trim();
        }
      }
    }

    for (final key in ['branch_name', 'branchName']) {
      final v = courier[key];
      if (v != null && v.toString().trim().isNotEmpty) {
        return v.toString().trim();
      }
    }
    return null;
  }

  /// True when the cached courier has enough fields for Profile UI (esp. branch).
  ///
  /// Login payload is **not** complete — it typically has only `branch_id`.
  static bool isLocalProfileComplete(Map<String, dynamic>? courier) {
    if (courier == null || courier.isEmpty) return false;
    return branchDisplayName(courier) != null;
  }

  /// Stable courier id from a login response.
  ///
  /// # REGRESSION: user id vs courier id
  /// Login returns both `user.id` (users table) and `courier.id` (couriers).
  /// Spreading `{...user, ...courier}` is usually OK, but any later full map
  /// replace from `GET /me` that prefers a user-shaped `id` will:
  /// - make [SyncManager] load the queue under the wrong key (Sync = 0)
  /// - trip [AuthNotifier.initialize] lastCourierId mismatch → wipe all local
  ///   deliveries
  ///
  /// Prefer **courier** map id — never use **user** id when both exist.
  static String courierIdFromLogin({
    required Map<String, dynamic> user,
    required Map<String, dynamic> courier,
  }) {
    final fromCourier = courier['id']?.toString().trim() ?? '';
    if (fromCourier.isNotEmpty) return fromCourier;
    // Rare fallback when courier object omits id.
    return courier['courier_id']?.toString().trim() ??
        user['courier_id']?.toString().trim() ??
        '';
  }

  /// Session map after login: user display fields + courier identity.
  ///
  /// Forces `id` to the **courier** id so `{...user, ...courier}` can never
  /// leave a bare user-only map with the wrong id, and so a later missing
  /// courier id cannot fall back to user id.
  static Map<String, dynamic> sessionCourierFromLogin({
    required Map<String, dynamic> user,
    required Map<String, dynamic> courier,
  }) {
    final merged = <String, dynamic>{...user, ...courier};
    final id = courierIdFromLogin(user: user, courier: courier);
    if (id.isNotEmpty) {
      merged['id'] = id;
    }
    return merged;
  }

  /// Fields that may change from `GET /me` / `PATCH /me` without meaning a
  /// different courier (sync identity).
  static const _profileFieldKeys = <String>{
    'name',
    'first_name',
    'middle_name',
    'last_name',
    'email',
    'phone_number',
    'profile_picture_url',
    'avatar',
    'is_active',
    'branch',
    'branch_id',
    'branch_name',
  };

  /// Identity keys owned by the courier row — must survive profile refresh.
  static const _identityKeys = <String>{'id', 'courier_code', 'courier_type'};

  /// Apply a profile API payload onto the existing session courier **without**
  /// changing sync identity (`id` / `courier_code` / `courier_type`).
  ///
  /// # REGRESSION GUARD
  /// Profile refresh must only patch display fields (name, email, branch,
  /// photo). Overwriting `id` reintroduces the wipe/empty-queue bugs above.
  /// Always use this (or [AuthNotifier.updateCourierProfile]) for `/me` —
  /// never [AuthNotifier.setAuthenticated] after login.
  static Map<String, dynamic> applyProfileUpdate(
    Map<String, dynamic>? existing,
    Map<String, dynamic> incoming,
  ) {
    final base = <String, dynamic>{...?existing};

    for (final key in _profileFieldKeys) {
      if (!incoming.containsKey(key)) continue;
      final value = incoming[key];
      if (key == 'branch' && value is Map) {
        base['branch'] = Map<String, dynamic>.from(
          value.map((k, v) => MapEntry(k.toString(), v)),
        );
      } else if (value != null) {
        base[key] = value;
      }
    }

    // Preserve identity from existing session when present.
    if (existing != null) {
      for (final key in _identityKeys) {
        final prev = existing[key];
        if (prev != null && prev.toString().trim().isNotEmpty) {
          base[key] = prev;
        }
      }
    } else {
      // First paint from /me only (no prior session) — take identity from API.
      for (final key in _identityKeys) {
        final v = incoming[key];
        if (v != null && v.toString().trim().isNotEmpty) {
          base[key] = v;
        }
      }
    }

    // Nested branch preferred; if API omitted it, keep previous.
    if (incoming['branch'] is! Map && existing?['branch'] is Map) {
      final ex = existing!['branch'] as Map;
      base['branch'] = Map<String, dynamic>.from(
        ex.map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    return base;
  }

  /// @Deprecated — use [applyProfileUpdate] so identity is never overwritten.
  static Map<String, dynamic> mergeCourier(
    Map<String, dynamic>? existing,
    Map<String, dynamic> incoming,
  ) => applyProfileUpdate(existing, incoming);

  /// `GET /me` — full courier profile (names, branch, `profile_picture_url`, …).
  Future<ApiResult<Map<String, dynamic>>> fetchProfile(ApiClient api) {
    return api.get<Map<String, dynamic>>('/me', parser: parseApiMap);
  }

  /// `PATCH /me` — update text fields and optional `profile_picture_url`.
  Future<ApiResult<Map<String, dynamic>>> updateProfile(
    ApiClient api, {
    required Map<String, dynamic> payload,
  }) {
    return api.patch<Map<String, dynamic>>(
      '/me',
      data: payload,
      parser: parseApiMap,
    );
  }

  /// Uploads a profile picture via `POST /me/media` (multipart).
  ///
  /// Enforces the 10MB size limit and allowed file extensions before the
  /// network call. Returns the API envelope; URL is usually at
  /// `data.url` or `data.profile_picture_url`.
  Future<ApiResult<Map<String, dynamic>>> uploadProfileMedia(
    ApiClient api, {
    required Uint8List bytes,
    required String filename,
  }) async {
    if (bytes.length > maxBytes) {
      return const ApiServerError<Map<String, dynamic>>(
        'File exceeds maximum allowed size of 10MB.',
      );
    }

    final lower = filename.toLowerCase();
    final ok = allowedExtensions.any((e) => lower.endsWith(e));
    if (!ok) {
      return const ApiServerError<Map<String, dynamic>>(
        'Unsupported file type. Allowed: jpeg, jpg, png, webp.',
      );
    }

    try {
      final formData = FormData.fromMap({
        'type': 'profile_picture',
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      });

      return await api.postMultipart<Map<String, dynamic>>(
        'me/media',
        formData: formData,
        parser: parseApiMap,
      );
    } catch (e) {
      return ApiServerError<Map<String, dynamic>>(e.toString());
    }
  }

  /// Pulls the uploaded URL out of a `/me/media` success envelope.
  static String? mediaUrlFromResponse(Map<String, dynamic> envelope) {
    final inner = envelope['data'];
    if (inner is Map) {
      final url = inner['url'] ?? inner['profile_picture_url'];
      final s = url?.toString();
      if (s != null && s.isNotEmpty) return s;
    }
    final top = envelope['url']?.toString();
    if (top != null && top.isNotEmpty) return top;
    return null;
  }

  /// Courier map from a `/me` or `PATCH /me` success envelope.
  static Map<String, dynamic>? courierFromResponse(
    Map<String, dynamic> envelope,
  ) {
    final data = envelope['data'];
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }
}
