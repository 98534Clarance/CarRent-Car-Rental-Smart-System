import 'package:carrent_smart_system/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a valid database profile', () {
    final profile = UserProfile.fromJson({
      'id': 'user-id',
      'full_name': 'Runner User',
      'email': 'runner@example.com',
      'role': 'runner',
      'is_active': true,
    });

    expect(profile.role, 'runner');
    expect(profile.isActive, isTrue);
  });

  test('fails clearly when required profile fields are null or malformed', () {
    final valid = <String, dynamic>{
      'id': 'user-id',
      'full_name': 'Runner User',
      'email': 'runner@example.com',
      'role': 'runner',
      'is_active': true,
    };

    for (final (field, value) in [
      ('id', null),
      ('full_name', null),
      ('email', null),
      ('role', null),
      ('is_active', null),
      ('is_active', 'true'),
    ]) {
      expect(
        () => UserProfile.fromJson({...valid, field: value}),
        throwsA(isA<FormatException>()),
        reason: 'Invalid profile field: $field',
      );
    }
  });
}
