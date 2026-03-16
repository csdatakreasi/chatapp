import '../models/user.dart';
import 'api_service.dart';
import 'auth_service.dart';

class UserService {
  final ApiService _apiService;
  final AuthService _authService;

  UserService({ApiService? apiService, AuthService? authService})
      : _apiService = apiService ?? ApiService(),
        _authService = authService ?? AuthService();

  Future<List<User>> getAllUsers() async {
    try {
      final token = await _authService.getToken();
      if (token == null) return [];

      final response = await _apiService.get(
        '/users',
        token: token,
      );

      final List<dynamic> usersJson = response as List<dynamic>;
      return usersJson
          .map((json) => User.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      print('Error fetching users: $e');
      return [];
    }
  }

  Future<String?> uploadProfilePicture(List<int> bytes, String filename) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return null;

      final response = await _apiService.postMultipart(
        '/users/profile-picture',
        bytes: bytes,
        filename: filename,
        token: token,
      );

      return response['profile_picture_url'] as String?;
    } catch (e) {
      print('Error uploading profile picture: $e');
      return null;
    }
  }

  Future<User?> updateProfile({
    String? name,
    String? phone,
    String? address,
    String? gender,
    String? dateOfBirth,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return null;

      final response = await _apiService.put(
        '/users/profile',
        body: {
          'name': name,
          'phone': phone,
          'address': address,
          'gender': gender,
          'date_of_birth': dateOfBirth,
        },
        token: token,
      );

      return User.fromJson(response as Map<String, dynamic>);
    } catch (e) {
      print('Error updating profile: $e');
      return null;
    }
  }
}
