// DOCS: docs/development-standards.md
// DOCS: docs/features/initial-sync.md — update that file when you edit this one.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/auth/auth_storage.dart';
import 'package:fsi_courier_app/core/services/profile_service.dart';
import 'package:fsi_courier_app/core/sync/delivery_bootstrap_service.dart';

/// Outcome of post-login bootstrap (profile + deliveries).
class InitialBootstrapResult {
  const InitialBootstrapResult._({
    required this.success,
    this.errorMessage,
    this.profileLoaded = false,
    this.deliveriesSynced = false,
  });

  factory InitialBootstrapResult.ok({
    required bool profileLoaded,
    required bool deliveriesSynced,
  }) => InitialBootstrapResult._(
    success: true,
    profileLoaded: profileLoaded,
    deliveriesSynced: deliveriesSynced,
  );

  factory InitialBootstrapResult.fail(String message) =>
      InitialBootstrapResult._(success: false, errorMessage: message);

  final bool success;
  final String? errorMessage;
  final bool profileLoaded;
  final bool deliveriesSynced;
}

/// Hooks for unit tests — production uses real [ProfileService] / bootstrap.
class InitialBootstrapHooks {
  const InitialBootstrapHooks({
    this.fetchProfile,
    this.fullDeliverySync,
    this.deltaDeliverySync,
    this.setNeedsFullResync,
  });

  final Future<ApiResult<Map<String, dynamic>>> Function(ApiClient client)?
  fetchProfile;

  final Future<void> Function(
    ApiClient client, {
    void Function(String message)? onProgress,
  })?
  fullDeliverySync;

  final Future<void> Function(
    ApiClient client, {
    void Function(String message)? onProgress,
  })?
  deltaDeliverySync;

  final Future<void> Function(bool value)? setNeedsFullResync;
}

/// Orchestrates **everything** that must be ready before the dashboard.
///
/// Waits for (in order):
/// 1. `GET /me` — names, photo, nested **branch** (identity-safe merge)
/// 2. Full delivery bootstrap — all statuses + bagsakan + cleanup
///
/// Does **not** allow early continue when only FOR_DELIVERY is ready.
class InitialBootstrapService {
  InitialBootstrapService({
    DeliveryBootstrapService? deliveryBootstrap,
    ProfileService? profileService,
    InitialBootstrapHooks? hooks,
  }) : _delivery = deliveryBootstrap ?? DeliveryBootstrapService.instance,
       _profile = profileService ?? ProfileService.instance,
       _hooks = hooks;

  static final InitialBootstrapService instance = InitialBootstrapService();

  final DeliveryBootstrapService _delivery;
  final ProfileService _profile;
  final InitialBootstrapHooks? _hooks;

  /// Runs profile then delivery sync. Does not call [AuthNotifier.markInitialSyncCompleted]
  /// — the UI marks complete only after [InitialBootstrapResult.success].
  Future<InitialBootstrapResult> run({
    required ApiClient client,
    required AuthNotifier authNotifier,
    required AuthStorage authStorage,
    required bool needsFullResync,
    void Function(String message)? onProgress,
  }) async {
    // ── 1) Profile (branch, names, photo) ─────────────────────────────────
    onProgress?.call('Loading your profile...');
    final profileOk = await _loadProfile(
      client: client,
      authNotifier: authNotifier,
      authStorage: authStorage,
      onProgress: onProgress,
    );
    if (!profileOk) {
      return InitialBootstrapResult.fail(
        'Could not load your profile. Check your connection and try again.',
      );
    }

    // ── 2) Deliveries — always a FULL reseed on the post-login gate ───────
    // REGRESSION: early FOR_DELIVERY-only continue + delta-after-wipe left Home
    // empty (Deliveries/Failed/Misrouted = 0) while Dispatch (live API) still
    // showed counts. Gate always wipe+full sweeps ALL statuses. See
    // sync_clock_policy.dart / initialGateRequiresFullReseed().
    onProgress?.call('Downloading your deliveries...');

    try {
      final full = _hooks?.fullDeliverySync;
      if (full != null) {
        await full(client, onProgress: onProgress);
      } else {
        // Wipe + full status sweep. onForDeliveryReady unused — no early continue.
        await _delivery.clearAndSyncFromApiWithProgress(
          client,
          onProgress: onProgress,
          onForDeliveryReady: null,
        );
      }
      // needsFullResync param retained for API compatibility / logging only.
      if (!needsFullResync) {
        debugPrint(
          '[InitialBootstrap] needsFullResync=false but gate still ran FULL reseed',
        );
      }
    } catch (e) {
      // One-line only — full stacks make intentional network/test throws look
      // like uncaught framework crashes in `flutter test` output.
      debugPrint('[InitialBootstrap] delivery sync failed: $e');
      return InitialBootstrapResult.fail(
        'Could not download your deliveries. Check your connection and try again.',
      );
    }

    // Next cold start can use delta when safe.
    try {
      final setFlag = _hooks?.setNeedsFullResync;
      if (setFlag != null) {
        await setFlag(false);
      } else {
        await authStorage.setNeedsFullResync(false);
      }
    } catch (e) {
      debugPrint('[InitialBootstrap] setNeedsFullResync(false) failed: $e');
    }

    onProgress?.call('Almost done...');
    return InitialBootstrapResult.ok(
      profileLoaded: true,
      deliveriesSynced: true,
    );
  }

  /// `GET /me` + identity-safe merge. Hard-fails if profile cannot be loaded
  /// (user must retry — no incomplete dashboard).
  Future<bool> _loadProfile({
    required ApiClient client,
    required AuthNotifier authNotifier,
    required AuthStorage authStorage,
    void Function(String message)? onProgress,
  }) async {
    final ApiResult<Map<String, dynamic>> result;
    final fetch = _hooks?.fetchProfile;
    if (fetch != null) {
      result = await fetch(client);
    } else {
      result = await _profile.fetchProfile(client);
    }

    if (result is ApiSuccess<Map<String, dynamic>>) {
      final data = ProfileService.courierFromResponse(result.data);
      if (data != null) {
        final merged = await authNotifier.updateCourierProfile(data);
        ProfileService.markFetchedNow();
        final branch = ProfileService.branchDisplayName(merged);
        if (branch != null && branch.isNotEmpty) {
          onProgress?.call('Profile ready · $branch');
        } else {
          onProgress?.call('Profile ready');
        }
        return true;
      }
    }

    // Soft fallback only when local profile already has branch (re-entry).
    final local = await authStorage.getCourier();
    if (ProfileService.isLocalProfileComplete(local)) {
      debugPrint(
        '[InitialBootstrap] GET /me failed — using complete local profile',
      );
      onProgress?.call('Using saved profile');
      return true;
    }

    debugPrint('[InitialBootstrap] GET /me failed — blocking until retry');
    return false;
  }
}

/// Provider for DI / tests.
final initialBootstrapServiceProvider = Provider<InitialBootstrapService>(
  (ref) => InitialBootstrapService.instance,
);
