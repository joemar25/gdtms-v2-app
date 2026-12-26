import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/config.dart';
import 'package:fsi_courier_app/core/constants.dart';
import 'package:fsi_courier_app/core/models/api/app_config.dart';
import 'package:fsi_courier_app/core/services/app_config_service.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  group('ConfigData.fromJson', () {
    test('parses a full server response', () {
      final data = ConfigData.fromJson({
        'min_free_storage_gb': 2.5,
        'sync_retention_days': 45,
        'max_barcodes_per_batch': 750,
        'max_failed_delivery_attempts': 5,
        'tat_days': 7,
        'local_data_retention_days': 4,
        'paid_delivery_retention_days': 2,
        'enable_global_search': true,
        'feature_bagsakan': false,
        'secure_screenshots': false,
      });

      expect(data.minFreeStorageGb, 2.5);
      expect(data.localDataRetentionDays, 4);
      expect(data.paidDeliveryRetentionDays, 2);
      expect(data.enableGlobalSearch, isTrue);
      expect(data.featureBagsakan, isFalse);
      expect(data.secureScreenshots, isFalse);
    });

    test(
      'falls back to today\'s hardcoded constants when keys are missing',
      () {
        final data = ConfigData.fromJson({});

        expect(data.localDataRetentionDays, kLocalDataRetentionDays);
        expect(data.paidDeliveryRetentionDays, kPaidDeliveryRetentionDays);
        expect(data.enableGlobalSearch, kEnableGlobalSearch);
        expect(data.featureBagsakan, isTrue);
        expect(data.secureScreenshots, kSecureScreenshots);
      },
    );

    test('default constructor matches today\'s hardcoded constants', () {
      final data = ConfigData();

      expect(data.localDataRetentionDays, kLocalDataRetentionDays);
      expect(data.paidDeliveryRetentionDays, kPaidDeliveryRetentionDays);
      expect(data.enableGlobalSearch, kEnableGlobalSearch);
      expect(data.secureScreenshots, kSecureScreenshots);
    });

    test('toJson/fromJson round-trips without losing data', () {
      final original = ConfigData.fromJson({
        'local_data_retention_days': 9,
        'enable_global_search': true,
        'feature_bagsakan': false,
      });

      final roundTripped = ConfigData.fromJson(original.toJson());

      expect(roundTripped.localDataRetentionDays, 9);
      expect(roundTripped.enableGlobalSearch, isTrue);
      expect(roundTripped.featureBagsakan, isFalse);
    });
  });

  group('AppConfigService', () {
    late MockApiClient mockApiClient;
    late AppConfigService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockApiClient = MockApiClient();
      service = AppConfigService(mockApiClient);
    });

    test(
      'current() returns hardcoded defaults when nothing is cached',
      () async {
        final data = await service.current();

        expect(data.localDataRetentionDays, kLocalDataRetentionDays);
        expect(data.paidDeliveryRetentionDays, kPaidDeliveryRetentionDays);
      },
    );

    test(
      'refresh() caches a successful response for current() to read back',
      () async {
        when(
          () => mockApiClient.get<Map<String, dynamic>>(
            '/app-config',
            parser: any(named: 'parser'),
          ),
        ).thenAnswer(
          (_) async => ApiSuccess({
            'success': true,
            'data': {
              'local_data_retention_days': 7,
              'enable_global_search': true,
            },
          }),
        );

        final fresh = await service.refresh();
        expect(fresh.localDataRetentionDays, 7);

        // A brand-new service instance (simulating the next app launch) should
        // read the persisted cache, not the hardcoded defaults.
        final reloaded = await AppConfigService(mockApiClient).current();
        expect(reloaded.localDataRetentionDays, 7);
      },
    );

    test('refresh() silently keeps existing values on failure', () async {
      when(
        () => mockApiClient.get<Map<String, dynamic>>(
          '/app-config',
          parser: any(named: 'parser'),
        ),
      ).thenAnswer((_) async => const ApiNetworkError('offline'));

      final data = await service.refresh();

      expect(data.localDataRetentionDays, kLocalDataRetentionDays);
    });
  });
}
