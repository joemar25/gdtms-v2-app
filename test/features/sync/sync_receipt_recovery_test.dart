import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/database/app_database.dart';
import 'package:fsi_courier_app/core/database/database_providers.dart';
import 'package:fsi_courier_app/core/database/local_delivery_dao.dart';
import 'package:fsi_courier_app/core/database/sync_operations_dao.dart';
import 'package:fsi_courier_app/core/models/sync_operation.dart';
import 'package:fsi_courier_app/core/providers/connectivity_provider.dart';
import 'package:fsi_courier_app/core/providers/sync_provider.dart';

class ReceiptApi extends Mock implements ApiClient {}

class ReceiptDeliveries extends Mock implements LocalDeliveryDao {}

class ReceiptAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
    isAuthenticated: true,
    courier: {'id': 'courier-1'},
    themeMode: ThemeMode.light,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    registerFallbackValue(Uint8List(0));
  });
  late Directory directory;
  late ProviderContainer container;
  late ReceiptApi api;
  late ReceiptDeliveries deliveries;
  var online = true;
  const dao = SyncOperationsDao.instance;

  Future<void> enqueue(
    String id, {
    String status = 'pending',
    int retries = 0,
    String? media,
  }) => dao.insert(
    SyncOperation(
      id: id,
      courierId: 'courier-1',
      barcode: 'BAR-$id',
      operationType: 'UPDATE_STATUS',
      payloadJson: jsonEncode({'delivery_status': 'DELIVERED'}),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      status: status,
      retryCount: retries,
      mediaPathsJson: media,
    ),
  );

  void respond(ApiResult<Map<String, dynamic>> Function(Invocation) response) {
    when(
      () => api.patch<Map<String, dynamic>>(
        any(),
        data: any(named: 'data'),
        extraHeaders: any(named: 'extraHeaders'),
        parser: any(named: 'parser'),
      ),
    ).thenAnswer((call) async => response(call));
  }

  ApiSuccess<Map<String, dynamic>> acknowledge(
    Invocation call, {
    String outcome = 'applied',
  }) {
    final headers = call.namedArguments[#extraHeaders] as Map;
    final id = headers['X-Request-ID'];
    return ApiSuccess({
      'data': <String, dynamic>{'delivery_status': 'DELIVERED'},
      'sync_receipt': {
        'operation_id': id,
        'barcode': 'BAR-$id',
        'timeline_id': 1,
        'outcome': outcome,
      },
    });
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('sync-receipt-test-');
    AppDatabase.debugDatabasePath = '${directory.path}/sync.sqlite';
    api = ReceiptApi();
    deliveries = ReceiptDeliveries();
    online = true;
    when(
      () => deliveries.updateFromJson(any(), any()),
    ).thenAnswer((_) async {});
    when(() => deliveries.deleteOldSynced(any())).thenAnswer((_) async => 0);
    container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith(ReceiptAuth.new),
        localDeliveryDaoProvider.overrideWithValue(deliveries),
        isOnlineProvider.overrideWith((ref) => online),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    // Let best-effort cleanup/anchor writes settle before closing the test DB.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await AppDatabase.debugResetForTests();
    AppDatabase.debugDatabasePath = null;
    await directory.delete(recursive: true);
  });

  test(
    'missing or mismatched acknowledgements remain failed and retain payloads',
    () async {
      await enqueue('missing');
      respond((_) => const ApiSuccess({'success': true}));
      await container
          .read(syncManagerProvider.notifier)
          .requestFlush(awaitIdle: true);
      final entry = (await dao.getAll('courier-1')).single;
      expect(entry.status, 'failed');
      expect(entry.retryCount, 1);
      expect(entry.payload['delivery_status'], 'DELIVERED');
      verifyNever(() => deliveries.updateFromJson(any(), any()));
    },
  );

  test('rejected immutable updates are not silently marked synced', () async {
    await enqueue('conflict');
    respond(
      (_) => const ApiConflict(
        'Already delivered',
        data: {'code': 'DELIVERY_IMMUTABLE'},
      ),
    );
    await container
        .read(syncManagerProvider.notifier)
        .requestFlush(awaitIdle: true);
    expect((await dao.getAll('courier-1')).single.status, 'conflict');
  });

  test(
    'voided acknowledgement is synced with its historical outcome visible',
    () async {
      await enqueue('voided');
      respond((call) => acknowledge(call, outcome: 'voided'));
      await container
          .read(syncManagerProvider.notifier)
          .requestFlush(awaitIdle: true);
      final entry = (await dao.getAll('courier-1')).single;
      expect(entry.status, 'synced');
      expect(entry.lastError, contains('voided history'));
    },
  );

  test('one flush drains more than a five-entry batch', () async {
    for (var i = 0; i < 12; i++) {
      await enqueue('batch-$i');
    }
    respond(acknowledge);
    await container
        .read(syncManagerProvider.notifier)
        .requestFlush(awaitIdle: true);
    expect(
      (await dao.getAll(
        'courier-1',
      )).where((entry) => entry.status == 'synced').length,
      12,
    );
  });

  test(
    'manual retry resets exhausted attempts immediately and preserves operation ID',
    () async {
      await enqueue('exhausted', status: 'failed', retries: 10);
      await dao.updateStatus(
        'exhausted',
        'failed',
        lastAttemptAt: DateTime.now().millisecondsSinceEpoch,
      );
      expect(await dao.getPending('courier-1'), isEmpty);
      respond(acknowledge);
      await container.read(syncManagerProvider.notifier).retryAllFailed();
      final entry = (await dao.getAll('courier-1')).single;
      expect(entry.id, 'exhausted');
      expect(entry.status, 'synced');
      expect(entry.retryCount, 0);
    },
  );

  test('offline retry leaves the failed queue untouched', () async {
    await enqueue('offline', status: 'failed', retries: 10);
    online = false;
    final notifier = container.read(syncManagerProvider.notifier);
    await notifier.retrySingle('offline');
    await notifier.retryAllFailed();
    expect((await dao.getAll('courier-1')).single.retryCount, 10);
    verifyNever(
      () => api.patch<Map<String, dynamic>>(
        any(),
        data: any(named: 'data'),
        extraHeaders: any(named: 'extraHeaders'),
        parser: any(named: 'parser'),
      ),
    );
  });

  test('database reopen recovers interrupted processing operations', () async {
    await enqueue('interrupted', status: 'processing');
    await AppDatabase.debugResetForTests();
    final entry = (await dao.getPending('courier-1')).single;
    expect(entry.id, 'interrupted');
    expect(entry.status, 'pending');
  });

  test(
    'a voided source cannot propagate a different web outcome to its group',
    () async {
      await enqueue('source', status: 'synced');
      await dao.updateStatus(
        'source',
        'synced',
        payloadJson: jsonEncode({
          'delivery_status': 'DELIVERED',
          '_sync_receipt': {'outcome': 'voided'},
        }),
      );
      await dao.insert(
        SyncOperation(
          id: 'submit-group',
          courierId: 'courier-1',
          barcode: 'BAGSAKAN_1',
          operationType: 'SUBMIT_BAGSAKAN',
          payloadJson: jsonEncode({'id': 1, 'source_barcode': 'BAR-source'}),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await container
          .read(syncManagerProvider.notifier)
          .requestFlush(awaitIdle: true);
      final group = (await dao.getAll(
        'courier-1',
      )).firstWhere((entry) => entry.id == 'submit-group');
      expect(group.status, 'conflict');
      expect(group.lastError, contains('Review the group'));
      // Retention of the acknowledged source must never bypass the guard.
      await dao.deleteByStatus('courier-1', 'synced');
      await container
          .read(syncManagerProvider.notifier)
          .retrySingle('submit-group');
      expect((await dao.getAll('courier-1')).single.status, 'conflict');
      verifyNever(
        () => api.post<Map<String, dynamic>>(
          any(),
          data: any(named: 'data'),
          extraHeaders: any(named: 'extraHeaders'),
          parser: any(named: 'parser'),
        ),
      );
    },
  );

  test(
    'reopens retained legacy auto-resolved evidence for acknowledgement',
    () async {
      await enqueue('legacy', status: 'synced');
      await dao.updateStatus(
        'legacy',
        'synced',
        lastError: 'Resolved: Delivery is immutable',
      );
      await AppDatabase.debugResetForTests();
      final entry = (await dao.getPending('courier-1')).single;
      expect(entry.id, 'legacy');
      expect(entry.status, 'pending');
      expect(entry.lastError, contains('acknowledgement'));
    },
  );

  test(
    'background database open never resets a live processing operation',
    () async {
      await enqueue('live', status: 'processing');
      await AppDatabase.debugResetForTests();
      await AppDatabase.getInstance(recoverInterrupted: false);
      expect((await dao.getAll('courier-1')).single.status, 'processing');
    },
  );

  test('retry after a lost PATCH response reuses uploaded proof', () async {
    final image = File('${directory.path}/stable-proof.jpg');
    await image.writeAsBytes([1, 2, 3]);
    await enqueue('lost-response', media: jsonEncode({'pod': image.path}));
    when(
      () => api.uploadMedia<Map<String, dynamic>>(
        barcode: any(named: 'barcode'),
        bytes: any(named: 'bytes'),
        filename: any(named: 'filename'),
        type: any(named: 'type'),
        parser: any(named: 'parser'),
      ),
    ).thenAnswer(
      (_) async =>
          const ApiSuccess({'url': 'https://example.com/stable-proof.jpg'}),
    );
    respond((_) => const ApiServerError('Response lost'));
    await container
        .read(syncManagerProvider.notifier)
        .requestFlush(awaitIdle: true);
    expect((await dao.getAll('courier-1')).single.status, 'failed');
    respond(acknowledge);
    await container
        .read(syncManagerProvider.notifier)
        .retrySingle('lost-response');
    expect((await dao.getAll('courier-1')).single.status, 'synced');
    verify(
      () => api.uploadMedia<Map<String, dynamic>>(
        barcode: any(named: 'barcode'),
        bytes: any(named: 'bytes'),
        filename: any(named: 'filename'),
        type: any(named: 'type'),
        parser: any(named: 'parser'),
      ),
    ).called(1);
  });

  test(
    'missing proof prevents PATCH even when another image uploaded',
    () async {
      final image = File('${directory.path}/proof.jpg');
      await image.writeAsBytes([1, 2, 3]);
      await enqueue(
        'proof',
        media: jsonEncode({
          'pod': image.path,
          'selfie': '${directory.path}/missing.jpg',
        }),
      );
      when(
        () => api.uploadMedia<Map<String, dynamic>>(
          barcode: any(named: 'barcode'),
          bytes: any(named: 'bytes'),
          filename: any(named: 'filename'),
          type: any(named: 'type'),
          parser: any(named: 'parser'),
        ),
      ).thenAnswer(
        (_) async => const ApiSuccess({'url': 'https://example.com/proof.jpg'}),
      );
      await container
          .read(syncManagerProvider.notifier)
          .requestFlush(awaitIdle: true);
      final entry = (await dao.getAll('courier-1')).single;
      expect(entry.status, 'failed');
      expect(entry.payload['_uploaded_media'], contains('pod'));
      expect(await image.exists(), isTrue);
      verifyNever(
        () => api.patch<Map<String, dynamic>>(
          any(),
          data: any(named: 'data'),
          extraHeaders: any(named: 'extraHeaders'),
          parser: any(named: 'parser'),
        ),
      );
    },
  );
}
