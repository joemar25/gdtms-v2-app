import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/features/legal/terms_screen.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  group('refreshTermsCache', () {
    late MockApiClient mockApiClient;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockApiClient = MockApiClient();
    });

    void stubTermsResponse(Map<String, dynamic> data) {
      when(
        () => mockApiClient.get<Map<String, dynamic>>(
          '/terms-and-conditions',
          parser: any(named: 'parser'),
        ),
      ).thenAnswer((_) async => ApiSuccess({'success': true, 'data': data}));
    }

    test(
      'caches a successful response so currentTermsLastUpdated() reflects it',
      () async {
        stubTermsResponse({
          'content': '# Terms\n\nUpdated content.',
          'last_updated': 'December 2026',
        });

        final result = await refreshTermsCache(mockApiClient);

        expect(result?.content, '# Terms\n\nUpdated content.');
        expect(result?.lastUpdated, 'December 2026');
        expect(await currentTermsLastUpdated(), 'December 2026');
      },
    );

    test('leaves the cache untouched on failure', () async {
      when(
        () => mockApiClient.get<Map<String, dynamic>>(
          '/terms-and-conditions',
          parser: any(named: 'parser'),
        ),
      ).thenAnswer((_) async => const ApiNetworkError('offline'));

      final result = await refreshTermsCache(mockApiClient);

      expect(result, isNull);
      expect(await currentTermsLastUpdated(), kBundledTermsLastUpdated);
    });

    test('replaces a stale cache — this is the gap the boot-time call closes: '
        'currentTermsLastUpdated() only ever reflects whatever was last '
        'cached, it never reaches the network on its own', () async {
      SharedPreferences.setMockInitialValues({
        'terms_content_cache_v1':
            '{"content":"old","last_updated":"April 2026"}',
      });
      expect(await currentTermsLastUpdated(), 'April 2026');

      stubTermsResponse({'content': 'new', 'last_updated': 'May 2026'});

      await refreshTermsCache(mockApiClient);

      expect(await currentTermsLastUpdated(), 'May 2026');
    });
  });
}
