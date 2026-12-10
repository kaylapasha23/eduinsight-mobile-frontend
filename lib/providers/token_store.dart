import 'package:shared_preferences/shared_preferences.dart';

const _tokenKey = 'access_token';
const _tokenSavedAtKey = 'access_token_saved_at';
const _apiBaseUrlKey = 'active_api_base_url';

// Simpan token — pakai SharedPreferences agar persist setelah hard refresh di Flutter Web
Future<void> saveToken(String token) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_tokenKey, token);
  await prefs.setInt(
    _tokenSavedAtKey,
    DateTime.now().millisecondsSinceEpoch ~/ 1000,
  );
}

// Baca token
Future<String?> readToken() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_tokenKey);
}

// Alias dari readToken (dipakai oleh AuthService)
Future<String?> getToken() => readToken();

// Baca timestamp lokal (detik) saat token disimpan untuk menghindari bug selisih jam perangkat vs server
Future<int?> getTokenSavedAt() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getInt(_tokenSavedAtKey);
}

// Simpan & baca root API URL yang berhasil dipakai saat login (mis. https://.../api atau http://localhost:5001/api)
Future<void> saveApiBaseUrl(String apiBaseUrl) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_apiBaseUrlKey, apiBaseUrl);
}

Future<String?> getApiBaseUrl() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_apiBaseUrlKey);
}

// Hapus token saat logout
Future<void> clearToken() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_tokenKey);
  await prefs.remove(_tokenSavedAtKey);
  await prefs.remove(_apiBaseUrlKey);
}