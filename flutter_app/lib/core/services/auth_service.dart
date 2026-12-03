import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import '../repositories/user_repository.dart';

/// Authentication Service - Manages current user session
class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final UserRepository _userRepository = UserRepository();
  User? _currentUser;

  User? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  String? get currentUserId => _currentUser?.id;

  /// Initialize auth service (call on app start)
  Future<bool> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('current_user_id');

    if (userId != null) {
      _currentUser = await _userRepository.getUserById(userId);
      return _currentUser != null;
    }
    return false;
  }

  /// Login
  Future<User?> login(String email, String password) async {
    final user = await _userRepository.login(email, password);
    
    if (user != null) {
      _currentUser = user;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('current_user_id', user.id);
    }
    
    return user;
  }

  /// Register
  Future<User> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final user = await _userRepository.createUser(
      name: name,
      email: email,
      password: password,
    );

    _currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_user_id', user.id);

    return user;
  }

  /// Logout
  Future<void> logout() async {
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('current_user_id');
  }

  /// Change password
  Future<bool> changePassword(String oldPassword, String newPassword) async {
    if (_currentUser == null) return false;
    return await _userRepository.changePassword(
      _currentUser!.id,
      oldPassword,
      newPassword,
    );
  }
}
