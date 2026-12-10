import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/app_database.dart';
import '../services/academic_api_service.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import 'token_store.dart';

class AuthProvider extends ChangeNotifier {
  bool _isLoading = false;
  bool _isLoggedIn = false;
  String? _errorMessage;
  Map<String, dynamic>? _user;
  String? _token;

  // Getters
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _isLoggedIn;
  String? get errorMessage => _errorMessage;
  Map<String, dynamic>? get user => _user;
  String? get token => _token;
  String get userName => _user?['name'] as String? ?? 'Mahasiswa';
  String get userEmail => _user?['email'] as String? ?? '';
  String get userRole => _user?['role'] as String? ?? 'mahasiswa';
  String get userNim => _user?['nim'] as String? ?? '-';
  String get userProdi => _user?['prodi'] as String? ?? 'Teknik Informatika';
  String get userFakultas => _user?['fakultas'] as String? ?? 'Ilmu Komputer';
  String get userAngkatan => _user?['angkatan'] as String? ?? '2026';
  int get userSemester => _user?['semester'] as int? ?? 1;

  /// Inisialisasi — cek apakah sudah ada token tersimpan dan masih valid (belum kedaluwarsa)
  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    final loggedIn = await AuthService.isLoggedIn();
    if (loggedIn) {
      _isLoggedIn = true;
      _user = await AuthService.getUser();
      _token = await AuthService.getToken();
      if (_user == null) {
        // Ambil ulang profil dari server jika user JSON lokal sempat hilang
        final prof = await AuthService.getProfile();
        final statusCode = prof['statusCode'];
        if (prof['success'] == true && prof['data'] is Map) {
          final dataMap = Map<String, dynamic>.from(prof['data']);
          final nestedUser = dataMap['user'];
          _user = nestedUser is Map
              ? Map<String, dynamic>.from(nestedUser)
              : dataMap;
        } else if (statusCode == 401) {
          // Hanya hapus sesi jika server secara eksplisit menolak token (401)
          await _clearLocalUserCaches();
          await clearToken();
          _isLoggedIn = false;
          _token = null;
        }
      }
    } else {
      await _clearLocalUserCaches();
      _isLoggedIn = false;
      _user = null;
      _token = null;
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Login
  Future<bool> login({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await AuthService.login(
      email: email,
      password: password,
    );

    _isLoading = false;

    if (result['success'] == true) {
      // Bersihkan cache user sebelumnya agar tidak bocor ke akun baru
      await _clearLocalUserCaches();
      _isLoggedIn = true;
      _user = result['data']['user'];
      _token = result['data']['token'];
      await saveToken(result['data']['token']);
      debugPrint('token tersimpan: ${await readToken()}');
      // Segera sinkronkan token FCM perangkat ke akun yang baru login & muat notifikasi miliknya
      NotificationService.syncFcmTokenForCurrentUser();
      NotificationService.fetchNotificationsFromBackend();
      _errorMessage = null;
      notifyListeners();
      return true;
    } else {
      _errorMessage = result['message'] ?? 'Login gagal.';
      notifyListeners();
      return false;
    }
  }

  /// Reset Password
  Future<bool> resetPassword({
    required String email,
    required String newPassword,
    required String confirmPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await AuthService.resetPassword(
      email: email,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );

    _isLoading = false;

    if (result['success'] == true) {
      _errorMessage = null;
      notifyListeners();
      return true;
    } else {
      _errorMessage = result['message'] ?? 'Gagal menyetel ulang password.';
      notifyListeners();
      return false;
    }
  }

  /// Bersihkan seluruh cache lokal per-user (Drift SQLite, SharedPreferences tugas, riwayat notifikasi)
  Future<void> _clearLocalUserCaches() async {
    NotificationService.clearHistory();
    await AppDb.instance.clearAllUserCaches();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('kelas_user_completed');
      await prefs.remove('kelas_late_tasks');
      await prefs.remove('kelas_files_json');
      await prefs.remove('kelas_links_json');
      await prefs.remove('kelas_cancelled');
    } catch (_) {}
  }

  /// Logout
  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();

    await AuthService.logout();
    AcademicApiService.resetCachedBase();
    await clearToken();
    await _clearLocalUserCaches();

    _isLoggedIn = false;
    _user = null;
    _token = null;
    _errorMessage = null;
    _isLoading = false;
    notifyListeners();
  }

  /// Clear error message
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}