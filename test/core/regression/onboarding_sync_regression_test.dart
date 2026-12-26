// =============================================================================
// ONBOARDING + SYNC REGRESSION SUITE
// =============================================================================
//
// These tests lock bugs fixed during profile/permissions/initial-sync work.
// If any fail, do **not** "fix" by weakening the assertion — the production
// symptom will return (empty Home, stuck permissions, wiped queue, etc.).
//
// | Bug | Symptom | Guard |
// |-----|---------|-------|
// | User id vs courier id on profile /me | Wipe local DB / Sync=0 | applyProfileUpdate |
// | Empty DB + lastSyncTime>0 | Deliveries stay 0 | resolveUpdatedSinceForSync |
// | Early FOR_DELIVERY continue | Incomplete Home | initial gate full reseed |
// | DEBUG tools pin permissions screen | Never leave after grants | nextRouteAfterPermissions |
// | Profile incomplete without branch | BRANCH shows "-" | isLocalProfileComplete |
//
// Run:
//   flutter test test/core/regression/ test/core/sync/ test/core/services/ \
//     test/features/permissions/
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/auth/auth_storage.dart';
import 'package:fsi_courier_app/core/services/profile_service.dart';
import 'package:fsi_courier_app/core/sync/initial_bootstrap_service.dart';
import 'package:fsi_courier_app/core/sync/sync_clock_policy.dart';
import 'package:fsi_courier_app/features/permissions/permissions_gate.dart';

/// In-memory auth storage for identity + bootstrap regression tests.
class _MemAuthStorage extends AuthStorage {
  Map<String, dynamic>? courier;
  String? lastId;
  int? lastSyncMs;
  bool needsFull = true;

  @override
  Future<void> setCourier(Map<String, dynamic> value) async {
    courier = Map<String, dynamic>.from(value);
  }

  @override
  Future<Map<String, dynamic>?> getCourier() async => courier;

  @override
  Future<void> setLastCourierId(String courierId) async => lastId = courierId;

  @override
  Future<String?> getLastCourierId() async => lastId;

  @override
  Future<void> setLastSyncTime(int timestampMs) async =>
      lastSyncMs = timestampMs;

  @override
  Future<int?> getLastSyncTime() async => lastSyncMs;

  @override
  Future<void> setNeedsFullResync(bool value) async => needsFull = value;

  @override
  Future<bool> needsFullResync() async => needsFull;

  @override
  Future<bool> isAuthenticated() async => courier != null;

  @override
  Future<bool> isInitialSyncCompleted() async => false;

  @override
  Future<void> setInitialSyncCompleted(bool completed) async {}

  @override
  Future<void> setToken(String token) async {}

  @override
  Future<String?> getToken() async => 'tok';

  @override
  Future<void> clearAll() async {
    courier = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ─────────────────────────────────────────────────────────────────────────
  // 1) COURIER IDENTITY — profile must never break sync keys
  // ─────────────────────────────────────────────────────────────────────────
  group('REGRESSION · courier identity', () {
    test('login session locks courier.id (not user.id)', () {
      // Login payload shape from API: user.id ≠ courier.id
      final session = ProfileService.sessionCourierFromLogin(
        user: {'id': 401, 'name': 'user', 'email': 'a@b.c'},
        courier: {'id': 543, 'courier_code': 'CC01364', 'branch_id': 5},
      );
      expect(
        session['id']?.toString(),
        '543',
        reason:
            'Sync queue + lastCourierId wipe key MUST be courier id. '
            'Using user id 401 causes Sync=0 and eventual local wipe.',
      );
      expect(session['email'], 'a@b.c');
    });

    test('GET /me with user-shaped id cannot overwrite session courier id', () {
      final existing = <String, dynamic>{
        'id': 543,
        'courier_code': 'CC01364',
        'courier_type': 'fm',
      };
      // Simulated /me that returns users-table id as top-level "id"
      final fromMe = <String, dynamic>{
        'id': 401,
        'name': 'Test',
        'branch': {'branch_name': 'Albay'},
        'profile_picture_url': 'https://x/y.jpg',
      };
      final merged = ProfileService.applyProfileUpdate(existing, fromMe);
      expect(merged['id']?.toString(), '543');
      expect(merged['courier_code'], 'CC01364');
      expect(ProfileService.branchDisplayName(merged), 'Albay');
    });

    test(
      'updateCourierProfile keeps lastCourierId stable (no wipe on next cold start)',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = _MemAuthStorage();
        storage.courier = {
          'id': 543,
          'courier_code': 'CC01364',
          'name': 'acct',
        };
        storage.lastId = '543';

        final container = ProviderContainer(
          overrides: [
            authStorageProvider.overrideWithValue(storage),
            initialThemeModeProvider.overrideWithValue(ThemeMode.light),
          ],
        );
        addTearDown(container.dispose);

        final auth = container.read(authProvider.notifier);
        await auth.setAuthenticated(courier: storage.courier!);
        expect(storage.lastId, '543');

        // Profile refresh with a hostile id — must not flip lastCourierId.
        await auth.updateCourierProfile({
          'id': 401,
          'branch': {'branch_name': 'Albay'},
          'email': 'n@e.com',
        });

        expect(storage.lastId, '543');
        expect(container.read(authProvider).courier?['id']?.toString(), '543');
        // Simulate cold-start wipe condition: would fire if ids diverged.
        final current = container.read(authProvider).courier?['id']?.toString();
        final last = storage.lastId;
        expect(
          current == last,
          isTrue,
          reason: 'initialize() wipes local DB when these differ',
        );
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────────
  // 2) EMPTY DB + DELTA TRAP
  // ─────────────────────────────────────────────────────────────────────────
  group('REGRESSION · empty DB forces full sweep', () {
    test('stale lastSyncTime cannot choose delta when table is empty', () {
      final resolved = resolveUpdatedSinceForSync(
        localDeliveryRowCount: 0,
        storedLastSyncTimeMs: 1_700_000_000_000,
      );
      expect(
        resolved,
        isNull,
        reason:
            'Delta with empty local_deliveries leaves Deliveries/Failed at 0 forever',
      );
    });

    test('wipe invariant: mustResetSyncClockAfterLocalWipe', () {
      expect(
        mustResetSyncClockAfterLocalWipe(localDeliveryRowCountAfterWipe: 0),
        isTrue,
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // 3) INITIAL SYNC HARD GATE
  // ─────────────────────────────────────────────────────────────────────────
  group('REGRESSION · initial sync hard gate', () {
    late ProviderContainer container;
    late _MemAuthStorage storage;
    late AuthNotifier auth;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = _MemAuthStorage()
        ..courier = {'id': 543, 'courier_code': 'CC01364', 'name': 'acct'}
        ..lastId = '543';
      container = ProviderContainer(
        overrides: [
          authStorageProvider.overrideWithValue(storage),
          initialThemeModeProvider.overrideWithValue(ThemeMode.light),
        ],
      );
      auth = container.read(authProvider.notifier);
      await auth.setAuthenticated(courier: storage.courier!);
    });

    tearDown(() {
      container.dispose();
      ProfileService.lastFetchedAt = null;
    });

    ApiClient client() =>
        ApiClient(authStorage: storage, onUnauthorized: () {});

    test(
      'profile failure blocks delivery sync (no partial dashboard)',
      () async {
        var deliveriesRan = false;
        final service = InitialBootstrapService(
          hooks: InitialBootstrapHooks(
            fetchProfile: (_) async =>
                const ApiNetworkError<Map<String, dynamic>>('down'),
            fullDeliverySync: (_, {onProgress}) async {
              deliveriesRan = true;
            },
          ),
        );

        final result = await service.run(
          client: client(),
          authNotifier: auth,
          authStorage: storage,
          needsFullResync: true,
        );

        expect(result.success, isFalse);
        expect(deliveriesRan, isFalse);
        expect(result.errorMessage, contains('profile'));
      },
    );

    test('delivery failure does not report success', () async {
      final service = InitialBootstrapService(
        hooks: InitialBootstrapHooks(
          fetchProfile: (_) async => const ApiSuccess({
            'data': {
              'id': 543,
              'branch': {'branch_name': 'Albay'},
            },
          }),
          fullDeliverySync: (_, {onProgress}) async {
            throw Exception('network');
          },
        ),
      );

      final result = await service.run(
        client: client(),
        authNotifier: auth,
        authStorage: storage,
        needsFullResync: true,
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('deliveries'));
    });

    test('success path always full-reseeds + clears needsFullResync', () async {
      var full = 0;
      var delta = 0;
      final flags = <bool>[];
      final service = InitialBootstrapService(
        hooks: InitialBootstrapHooks(
          fetchProfile: (_) async => const ApiSuccess({
            'data': {
              'id': 401, // must not win
              'branch': {'branch_name': 'Albay'},
            },
          }),
          fullDeliverySync: (_, {onProgress}) async => full++,
          deltaDeliverySync: (_, {onProgress}) async => delta++,
          setNeedsFullResync: (v) async => flags.add(v),
        ),
      );

      final result = await service.run(
        client: client(),
        authNotifier: auth,
        authStorage: storage,
        needsFullResync: false, // even when false → still full on gate
      );

      expect(result.success, isTrue);
      expect(full, 1);
      expect(delta, 0);
      expect(flags, [false]);
      expect(container.read(authProvider).courier?['id']?.toString(), '543');
      expect(
        ProfileService.branchDisplayName(container.read(authProvider).courier),
        'Albay',
      );
    });

    test('initialGateRequiresFullReseed is always true', () {
      expect(initialGateRequiresFullReseed(), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // 4) PERMISSIONS AUTO-ADVANCE (including DEBUG tools)
  // ─────────────────────────────────────────────────────────────────────────
  group('REGRESSION · permissions auto-advance', () {
    test('all granted + sync pending → /initial-sync (not stuck)', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: true,
          initialSyncCompleted: false,
        ),
        '/initial-sync',
      );
    });

    test('all granted + sync done → /dashboard', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: true,
          initialSyncCompleted: true,
        ),
        '/dashboard',
      );
    });

    test('incomplete grants stay on gate', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: false,
          initialSyncCompleted: false,
        ),
        isNull,
      );
    });

    test(
      'DEBUG preview must not block auto-exit when already on permissions path',
      () {
        // When path is /permissions-required and allReady, router uses
        // nextRouteAfterPermissions — not shouldForcePermissionsGate.
        // Force-in is only for other routes when incomplete.
        expect(
          shouldForcePermissionsGate(
            allReady: true,
            isDevPreviewRoute: true,
            path: '/dashboard',
          ),
          isFalse,
        );
        // Even with DEBUG tools, ready permissions still resolve a next route:
        expect(
          nextRouteAfterPermissions(
            locationReady: true,
            permissionsReady: true,
            initialSyncCompleted: false,
          ),
          isNotNull,
          reason:
              'DEBUG tools previously skipped auto-exit and trapped users on the gate',
        );
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────────
  // 5) BRANCH DISPLAY (login vs /me shapes)
  // ─────────────────────────────────────────────────────────────────────────
  group('REGRESSION · branch from GET /me', () {
    test('login-only branch_id is incomplete; nested branch completes', () {
      expect(
        ProfileService.isLocalProfileComplete({'id': 543, 'branch_id': 5}),
        isFalse,
        reason: 'BRANCH UI needs branch_name from GET /me',
      );
      expect(
        ProfileService.isLocalProfileComplete({
          'id': 543,
          'branch': {'branch_name': 'Albay'},
        }),
        isTrue,
      );
    });
  });
}
