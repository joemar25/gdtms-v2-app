import 'package:flutter_test/flutter_test.dart';

import 'package:fsi_courier_app/features/permissions/permissions_gate.dart';

void main() {
  group('nextRouteAfterPermissions', () {
    test('stays on gate when location not ready', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: false,
          permissionsReady: true,
          initialSyncCompleted: false,
        ),
        isNull,
      );
    });

    test('stays on gate when camera/notifications not ready', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: false,
          initialSyncCompleted: true,
        ),
        isNull,
      );
    });

    test('goes to initial-sync when all ready and sync not done', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: true,
          initialSyncCompleted: false,
        ),
        '/initial-sync',
      );
    });

    test('goes to dashboard when all ready and sync already done', () {
      expect(
        nextRouteAfterPermissions(
          locationReady: true,
          permissionsReady: true,
          initialSyncCompleted: true,
        ),
        '/dashboard',
      );
    });
  });

  group('shouldForcePermissionsGate', () {
    test('forces other routes when not ready', () {
      expect(
        shouldForcePermissionsGate(
          allReady: false,
          isDevPreviewRoute: false,
          path: '/dashboard',
        ),
        isTrue,
      );
    });

    test('does not force when already on permissions screen', () {
      expect(
        shouldForcePermissionsGate(
          allReady: false,
          isDevPreviewRoute: false,
          path: '/permissions-required',
        ),
        isFalse,
      );
    });

    test('does not force when all ready', () {
      expect(
        shouldForcePermissionsGate(
          allReady: true,
          isDevPreviewRoute: false,
          path: '/dashboard',
        ),
        isFalse,
      );
    });

    test('does not force dev preview routes (DEBUG open splash etc.)', () {
      expect(
        shouldForcePermissionsGate(
          allReady: false,
          isDevPreviewRoute: true,
          path: '/splash',
        ),
        isFalse,
      );
    });

    test('skips splash/update/legal even without preview flag', () {
      for (final path in ['/splash', '/update', '/terms', '/privacy']) {
        expect(
          shouldForcePermissionsGate(
            allReady: false,
            isDevPreviewRoute: false,
            path: path,
          ),
          isFalse,
          reason: path,
        );
      }
    });
  });
}
