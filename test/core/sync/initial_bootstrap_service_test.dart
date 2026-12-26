import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/auth/auth_storage.dart';
import 'package:fsi_courier_app/core/services/profile_service.dart';
import 'package:fsi_courier_app/core/sync/initial_bootstrap_service.dart';

/// Minimal [AuthStorage] stub — only what bootstrap touches.
class _MemAuthStorage extends AuthStorage {
  Map<String, dynamic>? courier;
  bool needsFull = true;
  String? lastId;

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
  Future<String?> getToken() async => 't';

  @override
  Future<void> clearAll() async {
    courier = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late _MemAuthStorage storage;
  late AuthNotifier auth;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = _MemAuthStorage();
    // Seed login snapshot (courier id only — no branch yet).
    storage.courier = {
      'id': 543,
      'courier_code': 'CC01364',
      'name': 'testacct',
    };
    storage.lastId = '543';

    container = ProviderContainer(
      overrides: [
        authStorageProvider.overrideWithValue(storage),
        initialThemeModeProvider.overrideWithValue(ThemeMode.light),
      ],
    );
    auth = container.read(authProvider.notifier);
    // Hydrate auth state from storage pattern used in app.
    await auth.setAuthenticated(courier: storage.courier!);
  });

  tearDown(() {
    container.dispose();
    ProfileService.lastFetchedAt = null;
  });

  ApiClient unusedClient() {
    // Bootstrap hooks never call real network when hooks are provided.
    return ApiClient(authStorage: storage, onUnauthorized: () {});
  }

  test(
    'success: profile then full delivery sync; clears needsFullResync',
    () async {
      final progress = <String>[];
      var fullSyncCalls = 0;
      var needsFullResyncSet = <bool>[];

      final service = InitialBootstrapService(
        hooks: InitialBootstrapHooks(
          fetchProfile: (_) async => const ApiSuccess<Map<String, dynamic>>({
            'success': true,
            'data': {
              'id': 401, // user-shaped id — must NOT replace courier 543
              'name': 'Test Account',
              'email': 'test@gmail.com',
              'branch': {'id': 5, 'branch_name': 'Albay', 'branch_code': 'ALB'},
            },
          }),
          fullDeliverySync: (_, {onProgress}) async {
            fullSyncCalls++;
            onProgress?.call('Downloading your deliveries...');
          },
          setNeedsFullResync: (v) async => needsFullResyncSet.add(v),
        ),
      );

      final result = await service.run(
        client: unusedClient(),
        authNotifier: auth,
        authStorage: storage,
        needsFullResync: true,
        onProgress: progress.add,
      );

      expect(result.success, isTrue);
      expect(result.profileLoaded, isTrue);
      expect(result.deliveriesSynced, isTrue);
      expect(fullSyncCalls, 1);
      expect(needsFullResyncSet, [false]);

      final courier = container.read(authProvider).courier!;
      expect(courier['id']?.toString(), '543', reason: 'identity preserved');
      expect(ProfileService.branchDisplayName(courier), 'Albay');
      expect(
        progress.any((p) => p.contains('profile') || p.contains('Profile')),
        isTrue,
      );
    },
  );

  test(
    'blocks dashboard when GET /me fails and local profile incomplete',
    () async {
      var deliveryCalled = false;
      final service = InitialBootstrapService(
        hooks: InitialBootstrapHooks(
          fetchProfile: (_) async =>
              const ApiNetworkError<Map<String, dynamic>>('offline'),
          fullDeliverySync: (_, {onProgress}) async {
            deliveryCalled = true;
          },
        ),
      );

      final result = await service.run(
        client: unusedClient(),
        authNotifier: auth,
        authStorage: storage,
        needsFullResync: true,
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('profile'));
      expect(
        deliveryCalled,
        isFalse,
        reason: 'must not sync deliveries if profile failed',
      );
    },
  );

  test('blocks when delivery sync throws', () async {
    final service = InitialBootstrapService(
      hooks: InitialBootstrapHooks(
        fetchProfile: (_) async => const ApiSuccess<Map<String, dynamic>>({
          'data': {
            'id': 543,
            'branch': {'branch_name': 'Albay'},
          },
        }),
        fullDeliverySync: (_, {onProgress}) async {
          throw Exception('network down');
        },
      ),
    );

    final result = await service.run(
      client: unusedClient(),
      authNotifier: auth,
      authStorage: storage,
      needsFullResync: true,
    );

    expect(result.success, isFalse);
    expect(result.errorMessage, contains('deliveries'));
  });

  test(
    'post-login gate always full-reseeds (even if needsFullResync false)',
    () async {
      var delta = 0;
      var full = 0;
      final service = InitialBootstrapService(
        hooks: InitialBootstrapHooks(
          fetchProfile: (_) async => const ApiSuccess<Map<String, dynamic>>({
            'data': {
              'id': 543,
              'branch': {'branch_name': 'Albay'},
            },
          }),
          fullDeliverySync: (_, {onProgress}) async => full++,
          deltaDeliverySync: (_, {onProgress}) async => delta++,
          setNeedsFullResync: (_) async {},
        ),
      );

      final result = await service.run(
        client: unusedClient(),
        authNotifier: auth,
        authStorage: storage,
        needsFullResync: false,
      );

      expect(result.success, isTrue);
      // Accuracy: gate never relies on delta (empty DB + lastSyncTime trap).
      expect(full, 1);
      expect(delta, 0);
    },
  );

  test('allows soft fallback when local profile already has branch', () async {
    await auth.updateCourierProfile({
      'branch': {'branch_name': 'Albay'},
    });
    var deliveryCalled = false;

    final service = InitialBootstrapService(
      hooks: InitialBootstrapHooks(
        fetchProfile: (_) async =>
            const ApiNetworkError<Map<String, dynamic>>('offline'),
        fullDeliverySync: (_, {onProgress}) async {
          deliveryCalled = true;
        },
        setNeedsFullResync: (_) async {},
      ),
    );

    final result = await service.run(
      client: unusedClient(),
      authNotifier: auth,
      authStorage: storage,
      needsFullResync: true,
    );

    expect(result.success, isTrue);
    expect(deliveryCalled, isTrue);
  });
}
