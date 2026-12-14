import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/token_store.dart' as store;

class AuthService {
  // Daftar URL backend dengan port 5001 (utama) dan 3000 (cadangan)
  // Mendukung Android Emulator (10.0.2.2), Web/Desktop (localhost & 127.0.0.1), dan HP Fisik Wi-Fi (192.168.100.24)
  static List<String> get _candidateBaseUrls => kReleaseMode
      ? const ['https://eduinsight-backend.vercel.app/api/auth']
      : const [
          'https://eduinsight-backend.vercel.app/api/auth',
          'http://localhost:3000/api/auth',
          'http://127.0.0.1:3000/api/auth',
          'http://10.0.2.2:3000/api/auth',
          'http://192.168.100.24:3000/api/auth',
          'http://localhost:5001/api/auth',
          'http://10.0.2.2:5001/api/auth',
        ];

  static String? _cachedWorkingUrl;

  static String _toApiRoot(String authBaseUrl) {
    return authBaseUrl.endsWith('/auth')
        ? authBaseUrl.substring(0, authBaseUrl.length - 5)
        : authBaseUrl;
  }

  static bool _isJsonResponse(http.Response res) {
    final ct = res.headers['content-type'] ?? '';
    if (ct.toLowerCase().contains('application/json')) return true;
    final body = res.body.trimLeft();
    return body.startsWith('{') || body.startsWith('[');
  }

  static const String _tokenKey = 'auth_token'; // hanya untuk membersihkan token lama
  static const String _userKey = 'auth_user';

  // ─────────────────────────────────────────
  // TOKEN (wrapper ke token_store.dart)
  // ─────────────────────────────────────────
  static Future<String?> getToken() => store.getToken();
  static Future<void> saveToken(String token) => store.saveToken(token);
  static Future<void> clearToken() => store.clearToken();

  /// Bangunkan server serverless (Vercel) lebih awal saat splash screen agar login pertama tidak timeout
  static Future<void> warmUpBackend() async {
    try {
      await http
          .get(Uri.parse('https://eduinsight-backend.vercel.app/'))
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Abaikan error warm-up
    }
  }

  /// Helper untuk POST dengan mencoba semua kandidat URL otomatis + auto-retry untuk cold start Vercel
  static Future<http.Response> _postWithFallback(
    String endpoint, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) async {
    final mergedHeaders = {
      'Content-Type': 'application/json',
      ...?headers,
    };
    final encodedBody = jsonEncode(body);

    final savedApiRoot = await store.getApiBaseUrl();
    final preferredAuthBase = savedApiRoot != null && savedApiRoot.isNotEmpty
        ? '$savedApiRoot/auth'
        : _cachedWorkingUrl;

    final candidates = <String>[
      if (preferredAuthBase != null) preferredAuthBase,
      ..._candidateBaseUrls.where((b) => b != preferredAuthBase),
    ];

    final int maxAttemptsPerHost = kReleaseMode ? 2 : 1;

    for (final base in candidates) {
      for (int attempt = 0; attempt < maxAttemptsPerHost; attempt++) {
        try {
          final res = await http
              .post(
                Uri.parse('$base/$endpoint'),
                headers: mergedHeaders,
                body: encodedBody,
              )
              .timeout(const Duration(seconds: 20));
          // Abaikan 404/5xx non-API sementara (mis. cold start Vercel atau port salah)
          if (res.statusCode == 404 || res.statusCode >= 500 || !_isJsonResponse(res)) {
            debugPrint('Lewati $base/$endpoint (status ${res.statusCode}, attempt ${attempt + 1})');
            if (attempt + 1 < maxAttemptsPerHost) {
              await Future.delayed(const Duration(milliseconds: 1200));
            }
            continue;
          }
          _cachedWorkingUrl = base;
          return res;
        } catch (e) {
          debugPrint('Gagal di $base (attempt ${attempt + 1}): $e');
          if (base == _cachedWorkingUrl) {
            _cachedWorkingUrl = null;
          }
          if (attempt + 1 < maxAttemptsPerHost) {
            await Future.delayed(const Duration(milliseconds: 1200));
          }
        }
      }
    }

    throw Exception(
      'Koneksi ke server melebihi batas waktu. Periksa koneksi internet Anda lalu coba lagi.',
    );
  }

  /// Helper untuk GET dengan mencoba semua kandidat URL otomatis + auto-retry untuk cold start Vercel
  static Future<http.Response> _getWithFallback(
    String endpoint, {
    Map<String, String>? headers,
  }) async {
    final savedApiRoot = await store.getApiBaseUrl();
    final preferredAuthBase = savedApiRoot != null && savedApiRoot.isNotEmpty
        ? '$savedApiRoot/auth'
        : _cachedWorkingUrl;

    final candidates = <String>[
      if (preferredAuthBase != null) preferredAuthBase,
      ..._candidateBaseUrls.where((b) => b != preferredAuthBase),
    ];

    final int maxAttemptsPerHost = kReleaseMode ? 2 : 1;

    for (final base in candidates) {
      for (int attempt = 0; attempt < maxAttemptsPerHost; attempt++) {
        try {
          final res = await http
              .get(
                Uri.parse('$base/$endpoint'),
                headers: headers,
              )
              .timeout(const Duration(seconds: 20));
          if (res.statusCode == 404 || res.statusCode >= 500 || !_isJsonResponse(res)) {
            debugPrint('Lewati $base/$endpoint (status ${res.statusCode}, attempt ${attempt + 1})');
            if (attempt + 1 < maxAttemptsPerHost) {
              await Future.delayed(const Duration(milliseconds: 1200));
            }
            continue;
          }
          _cachedWorkingUrl = base;
          return res;
        } catch (e) {
          debugPrint('Gagal di $base (attempt ${attempt + 1}): $e');
          if (base == _cachedWorkingUrl) {
            _cachedWorkingUrl = null;
          }
          if (attempt + 1 < maxAttemptsPerHost) {
            await Future.delayed(const Duration(milliseconds: 1200));
          }
        }
      }
    }

    throw Exception('Gagal terhubung ke server. Periksa koneksi internet Anda.');
  }

  // ─────────────────────────────────────────
  // LOGIN
  // ─────────────────────────────────────────
  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _postWithFallback(
        'login',
        body: {
          'email': email.trim(),
          'password': password,
        },
      );

      final decoded = jsonDecode(response.body);
      final Map<String, dynamic> data =
          decoded is Map<String, dynamic> ? decoded : {};

      if (response.statusCode == 200 && data['success'] == true) {
        // Dukung 2 bentuk: {data:{token,user}} atau {token,user} di level atas
        final payload = (data['data'] is Map<String, dynamic>)
            ? data['data'] as Map<String, dynamic>
            : data;

        final token = payload['token']?.toString();
        final user = payload['user'];

        if (token == null || token.isEmpty) {
          return {
            'success': false,
            'message': 'Server tidak mengirim token. Respons: ${response.body}',
          };
        }

        await _saveToken(token);
        if (_cachedWorkingUrl != null) {
          await store.saveApiBaseUrl(_toApiRoot(_cachedWorkingUrl!));
        }
        if (user is Map<String, dynamic>) {
          await _saveUser(user);
        }

        // Seragamkan bentuk supaya AuthProvider tetap membaca result['data']
        return {
          'success': true,
          'message': data['message'],
          'data': {'token': token, 'user': user},
        };
      }

      return data.isNotEmpty
          ? data
          : {'success': false, 'message': 'Respons server tidak valid.'};
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal terhubung ke server. Periksa koneksi internet Anda lalu coba lagi.',
      };
    }
  }

  // ─────────────────────────────────────────
  // RESET / LUPA PASSWORD
  // ─────────────────────────────────────────
  static Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String newPassword,
    required String confirmPassword,
  }) async {
    try {
      final response = await _postWithFallback(
        'reset-password',
        body: {
          'email': email.trim(),
          'newPassword': newPassword,
          'confirmPassword': confirmPassword,
        },
      );

      final data = jsonDecode(response.body);
      return data;
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal terhubung ke server. Periksa koneksi internet Anda lalu coba lagi.',
      };
    }
  }

  // ─────────────────────────────────────────
  // LOGOUT
  // ─────────────────────────────────────────
  static Future<Map<String, dynamic>> logout() async {
    final token = await getToken();
    final savedApiRoot = await store.getApiBaseUrl();
    final logoutBase = (savedApiRoot != null && savedApiRoot.isNotEmpty)
        ? '$savedApiRoot/auth'
        : (_cachedWorkingUrl ?? _candidateBaseUrls.first);
    // Selalu hapus session lokal lebih dulu agar logout instan & tidak pernah nyangkut
    await _clearSession();

    if (token == null || token.isEmpty) {
      return {'success': true, 'message': 'Sesi sudah berakhir.'};
    }

    try {
      final response = await http
          .post(
            Uri.parse('$logoutBase/logout'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({}),
          )
          .timeout(const Duration(seconds: 3));
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) return data;
    } catch (_) {
      // Sesi lokal sudah bersih, abaikan error jaringan saat logout
    }
    return {'success': true, 'message': 'Logout berhasil.'};
  }

  // ─────────────────────────────────────────
  // GET PROFILE
  // ─────────────────────────────────────────
  static Future<Map<String, dynamic>> getProfile() async {
    try {
      final token = await getToken();
      if (token == null) {
        return {'success': false, 'message': 'Token tidak ditemukan.'};
      }

      final response = await _getWithFallback(
        'profile',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return {
          ...decoded,
          'statusCode': response.statusCode,
        };
      }
      return {'success': false, 'statusCode': response.statusCode};
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal mengambil profil.\n($e)',
      };
    }
  }

  // ─────────────────────────────────────────
  // LOCAL TOKEN & USER MANAGEMENT
  // ─────────────────────────────────────────

  /// Simpan JWT token lewat token_store (SharedPreferences)
  static Future<void> _saveToken(String token) async {
    await saveToken(token);
  }

  /// Simpan user data ke SharedPreferences
  static Future<void> _saveUser(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user));
  }

  /// Ambil user data dari SharedPreferences
  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userString = prefs.getString(_userKey);
    if (userString == null) return null;
    try {
      return jsonDecode(userString);
    } catch (_) {
      return null;
    }
  }

  /// Alias dari getUser (dipakai oleh AuthProvider)
  static Future<Map<String, dynamic>?> getSavedUser() => getUser();

  /// Bersihkan session (logout)
  static Future<void> _clearSession() async {
    _cachedWorkingUrl = null;
    await clearToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_tokenKey); // bersihkan jika ada token lama
  }

  /// Cek secara lokal apakah token JWT sudah kedaluwarsa berdasarkan klaim `exp`
  /// Menggunakan durasi relatif (`exp - iat` vs `savedAt`) agar kebal terhadap selisih jam perangkat vs server.
  static bool isTokenExpired(String token, {int? savedAtSeconds}) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map && payload['exp'] is num) {
        final expSeconds = (payload['exp'] as num).toInt();
        final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;

        if (payload['iat'] is num) {
          final iatSeconds = (payload['iat'] as num).toInt();
          final ttlSeconds = expSeconds - iatSeconds;
          if (savedAtSeconds != null && ttlSeconds > 0) {
            return (nowSeconds - savedAtSeconds) >= (ttlSeconds - 30);
          }
          // Jika jam perangkat selisih jauh (>1 jam) dari server iat, jangan langsung anggap expired lokal
          if ((nowSeconds - iatSeconds).abs() > 3600) {
            return false;
          }
        }
        return nowSeconds >= (expSeconds - 30);
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  /// Cek apakah user sedang login dengan token yang masih valid (belum kedaluwarsa)
  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    if (token == null || token.isEmpty) return false;
    final savedAt = await store.getTokenSavedAt();
    if (isTokenExpired(token, savedAtSeconds: savedAt)) {
      await _clearSession();
      return false;
    }
    return true;
  }
}