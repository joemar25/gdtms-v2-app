import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_storage.dart';
import 'package:fsi_courier_app/core/database/app_database.dart';
import 'package:fsi_courier_app/core/database/error_log_dao.dart';
import 'package:fsi_courier_app/core/device/device_info.dart';
import 'package:fsi_courier_app/core/services/report_service.dart';

class MockApiClient extends Mock implements ApiClient {}

class MockAuthStorage extends Mock implements AuthStorage {}

class MockDeviceInfo extends Mock implements DeviceInfoService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await AppDatabase.debugResetForTests();
    AppDatabase.debugDatabasePath = inMemoryDatabasePath;
  });

  tearDown(() async {
    await AppDatabase.debugResetForTests();
    AppDatabase.debugDatabasePath = null;
  });

  for (final includeLogs in [true, false]) {
    test(
      'report preserves diagnostic context when includeLogs=$includeLogs',
      () async {
        final api = MockApiClient();
        final auth = MockAuthStorage();
        final device = MockDeviceInfo();
        when(() => auth.getDeviceId()).thenAnswer((_) async => 'device-123');
        when(() => device.deviceModel).thenAnswer((_) async => 'Pixel 6');
        when(() => device.osVersion).thenAnswer((_) async => '13');
        Map<String, dynamic>? sent;
        when(
          () => api.post<String>(
            '/courier/reports',
            data: any(named: 'data'),
            parser: any(named: 'parser'),
          ),
        ).thenAnswer((invocation) async {
          sent = invocation.namedArguments[#data] as Map<String, dynamic>;
          return const ApiSuccess<String>('RPT-0005');
        });

        await ErrorLogDao.instance.insert(
          level: 'error',
          context: 'scan',
          message: 'Dispatch scan failed',
          detail: 'Camera initialization failed',
          barcode: 'DISPATCH-123',
        );

        final result =
            await ReportService(
              apiClient: api,
              authStorage: auth,
              deviceInfo: device,
            ).submit(
              type: 'bug',
              severity: 'critical',
              summary: 'Scan Dispatch',
              includeLogs: includeLogs,
            );

        expect(result, isA<ApiSuccess<String>>());
        expect(sent!['message'], 'Scan Dispatch');
        final logs = sent!['logs'] as List;
        if (includeLogs) {
          expect(logs, hasLength(1));
          expect(
            logs.single,
            containsPair('detail', 'Camera initialization failed'),
          );
          expect(logs.single, containsPair('barcode', 'DISPATCH-123'));
          expect(logs.single['created_at'], isA<int>());
        } else {
          expect(logs, isEmpty);
        }
      },
    );
  }
}
