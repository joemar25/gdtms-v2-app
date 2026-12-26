import 'package:flutter_test/flutter_test.dart';

import 'package:fsi_courier_app/core/services/profile_service.dart';

void main() {
  group('ProfileService courier identity', () {
    test('courierIdFromLogin prefers courier id over user id', () {
      final id = ProfileService.courierIdFromLogin(
        user: {'id': 401, 'name': 'user'},
        courier: {'id': 543, 'courier_code': 'CC01364'},
      );
      expect(id, '543');
    });

    test('sessionCourierFromLogin never keeps user id when courier has id', () {
      final session = ProfileService.sessionCourierFromLogin(
        user: {
          'id': 401,
          'name': 'testacct',
          'email': 'test@gmail.com',
          'phone_number': '0917',
        },
        courier: {
          'id': 543,
          'courier_code': 'CC01364',
          'courier_type': 'fm',
          'branch_id': 5,
        },
      );
      expect(session['id']?.toString(), '543');
      expect(session['courier_code'], 'CC01364');
      expect(session['email'], 'test@gmail.com');
      expect(session['branch_id'], 5);
    });

    test('applyProfileUpdate adds branch without changing id', () {
      final existing = <String, dynamic>{
        'id': 543,
        'courier_code': 'CC01364',
        'courier_type': 'fm',
        'name': 'testacct',
        'branch_id': 5,
      };
      final fromMe = <String, dynamic>{
        // Simulated bad /me that returns user-shaped id
        'id': 401,
        'name': 'TEST Account',
        'first_name': 'TEST',
        'last_name': 'Account',
        'email': 'test@gmail.com',
        'profile_picture_url': 'https://example.com/p.jpg',
        'branch': {'id': 5, 'branch_name': 'Albay', 'branch_code': 'ALB'},
      };

      final merged = ProfileService.applyProfileUpdate(existing, fromMe);

      expect(merged['id']?.toString(), '543', reason: 'courier id must stick');
      expect(merged['courier_code'], 'CC01364');
      expect(merged['courier_type'], 'fm');
      expect(merged['email'], 'test@gmail.com');
      expect(ProfileService.branchDisplayName(merged), 'Albay');
      expect(merged['profile_picture_url'], 'https://example.com/p.jpg');
    });

    test('applyProfileUpdate keeps branch when PATCH omits it', () {
      final existing = <String, dynamic>{
        'id': 543,
        'courier_code': 'CC01364',
        'branch': {'branch_name': 'Albay'},
      };
      final patch = <String, dynamic>{
        'id': 543,
        'name': 'newname',
        'email': 'n@e.com',
      };
      final merged = ProfileService.applyProfileUpdate(existing, patch);
      expect(ProfileService.branchDisplayName(merged), 'Albay');
      expect(merged['id']?.toString(), '543');
      expect(merged['name'], 'newname');
    });

    test('isLocalProfileComplete false without branch name', () {
      expect(
        ProfileService.isLocalProfileComplete({'id': 543, 'branch_id': 5}),
        isFalse,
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
