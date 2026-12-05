import 'package:flutter/foundation.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../../domain/models/models.dart';

class AuthViewModel extends ChangeNotifier {
  final AuthRepository _authRepository;

  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _submitting = false;
  bool _testingConnection = false;
  String? _errorMessage;
  HealthStatus? _healthStatus;
  String? _connectionError;
  bool _disposed = false;

  AuthViewModel({required this._authRepository});

  String get initialBaseUrl => _authRepository.baseUrl;
  bool get isRegister => _isRegister;
  bool get obscurePassword => _obscurePassword;
  bool get submitting => _submitting;
  bool get testingConnection => _testingConnection;
  String? get errorMessage => _errorMessage;
  HealthStatus? get healthStatus => _healthStatus;
  String? get connectionError => _connectionError;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void setIsRegister(bool value) {
    if (_submitting) return;
    _isRegister = value;
    _errorMessage = null;
    _safeNotify();
  }

  void toggleObscurePassword() {
    _obscurePassword = !_obscurePassword;
    _safeNotify();
  }

  String? validateUsername(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) {
      return 'Please enter your username';
    }
    if (_isRegister && text.length < 3) {
      return 'Username must be at least 3 characters';
    }
    return null;
  }

  String? validatePassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) {
      return 'Please enter your password';
    }
    if (_isRegister && text.length < 4) {
      return 'Password must be at least 4 characters';
    }
    return null;
  }

  Future<void> testConnection(String serverUrl) async {
    _testingConnection = true;
    _connectionError = null;
    _healthStatus = null;
    _safeNotify();

    try {
      await _authRepository.setBaseUrl(serverUrl);
      final health = await _authRepository.checkHealth();
      _healthStatus = health;
      if (!health.ok && health.error != null) {
        _connectionError = health.error;
      }
    } catch (e) {
      _connectionError = e.toString();
    } finally {
      _testingConnection = false;
      _safeNotify();
    }
  }

  Future<bool> submit({
    required String username,
    required String password,
    String? email,
    required String serverUrl,
  }) async {
    _submitting = true;
    _errorMessage = null;
    _safeNotify();

    try {
      await _authRepository.setBaseUrl(serverUrl);
      if (_isRegister) {
        await _authRepository.register(
          username: username,
          password: password,
          email: email,
        );
      } else {
        await _authRepository.login(username: username, password: password);
      }
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = 'Connection error: $e';
      return false;
    } finally {
      _submitting = false;
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
