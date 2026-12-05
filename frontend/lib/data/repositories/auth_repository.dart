import 'package:flutter/foundation.dart';

import '../../domain/models/models.dart';
import '../services/api_service.dart';

class AuthRepository {
  final ApiService _apiService;

  AuthRepository({required this._apiService});

  String get baseUrl => _apiService.baseUrl;
  UserProfile? get user => _apiService.user;
  bool get isAuthenticated => _apiService.isAuthenticated;
  Listenable get authListenable => _apiService;

  Future<void> init() => _apiService.init();

  Future<void> setBaseUrl(String url) => _apiService.setBaseUrl(url);

  Future<HealthStatus> checkHealth() => _apiService.checkHealth();

  Future<UserProfile> login({
    required String username,
    required String password,
  }) {
    return _apiService.login(username: username, password: password);
  }

  Future<UserProfile> register({
    required String username,
    required String password,
    String? email,
  }) {
    return _apiService.register(
      username: username,
      password: password,
      email: email,
    );
  }

  Future<UserProfile> fetchMe() => _apiService.fetchMe();

  Future<void> logout() => _apiService.logout();
}
