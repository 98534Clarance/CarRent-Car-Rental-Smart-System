class UserProfile {
  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
  });

  final String id;
  final String fullName;
  final String email;
  final String role;
  final bool isActive;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('User profile field "$key" is invalid.');
      }
      return value;
    }

    final active = json['is_active'];
    if (active is! bool) {
      throw const FormatException('User profile field "is_active" is invalid.');
    }

    return UserProfile(
      id: requiredString('id'),
      fullName: requiredString('full_name'),
      email: requiredString('email'),
      role: requiredString('role'),
      isActive: active,
    );
  }
}
