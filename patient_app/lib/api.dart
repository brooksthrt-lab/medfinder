import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const apiBase = 'http://127.0.0.1:8000';
const _timeout = Duration(seconds: 8);

/// Set in main.dart: called when the server says our token is no longer valid.
void Function()? onSessionExpired;

class AuthException implements Exception {
  @override
  String toString() => 'Please log in again';
}

String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');

String? _token;

Future<bool> loadSession() async {
  final prefs = await SharedPreferences.getInstance();
  _token = prefs.getString('token');
  return _token != null;
}

Future<void> clearSession() async {
  _token = null;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('token');
}

Map<String, String> _headers() => {
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    };

String _detail(http.Response res) {
  try {
    final d = jsonDecode(res.body)['detail'];
    if (d is String) return d;
    if (d is List && d.isNotEmpty && d.first is Map) {
      return d.first['msg'].toString();
    }
  } catch (_) {}
  return 'Server replied ${res.statusCode}';
}

Future<void> _ensure(http.Response res, int expected) async {
  if (res.statusCode == expected) return;
  if (res.statusCode == 401 && _token != null) {
    await clearSession();
    onSessionExpired?.call();
    throw AuthException();
  }
  throw Exception(_detail(res));
}

// ---------- login ----------
Future<void> requestCode(String phone) async {
  final res = await http
      .post(Uri.parse('$apiBase/auth/request-code'),
          headers: _headers(), body: jsonEncode({'phone': phone}))
      .timeout(_timeout);
  await _ensure(res, 200);
}

Future<void> verifyCode(String phone, String code) async {
  final res = await http
      .post(Uri.parse('$apiBase/auth/verify-code'),
          headers: _headers(),
          body: jsonEncode({'phone': phone, 'code': code, 'role': 'patient'}))
      .timeout(_timeout);
  await _ensure(res, 200);
  final token = jsonDecode(res.body)['token'] as String;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('token', token);
  _token = token;
}

// ---------- data ----------
class Medicine {
  final String id;
  final String title;
  Medicine.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        title = [j['name'], j['strength'], j['form']]
            .where((s) => s != null)
            .join(' ');
}

class Reply {
  final String name;
  final String phone;
  final String? address;
  final bool available;
  final double? price;
  final int distanceM;
  final double lng;
  final double lat;

  Reply.fromJson(Map<String, dynamic> j)
      : name = j['name'],
        phone = j['phone'],
        address = j['address'],
        available = j['available'],
        price = (j['price_birr'] as num?)?.toDouble(),
        distanceM = j['distance_m'],
        lng = (j['lng'] as num).toDouble(),
        lat = (j['lat'] as num).toDouble();
}

class RequestState {
  final String status;
  final DateTime expiresAt;
  final List<Reply> replies;

  RequestState.fromJson(Map<String, dynamic> j)
      : status = j['status'],
        expiresAt = DateTime.parse(j['expires_at']),
        replies =
            (j['responses'] as List).map((r) => Reply.fromJson(r)).toList();
}

Future<List<Medicine>> searchMedicines(String q) async {
  final uri = Uri.parse('$apiBase/medicines/search')
      .replace(queryParameters: {'q': q});
  final res = await http.get(uri, headers: _headers()).timeout(_timeout);
  await _ensure(res, 200);
  return (jsonDecode(res.body) as List)
      .map((j) => Medicine.fromJson(j))
      .toList();
}

Future<({String id, int inRange})> createRequest(
    String medicineId, double lng, double lat) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/requests'),
        headers: _headers(),
        body: jsonEncode({
          'medicine_id': medicineId,
          'lng': lng,
          'lat': lat,
          'radius_m': 3000,
        }),
      )
      .timeout(_timeout);
  await _ensure(res, 201);
  final j = jsonDecode(res.body);
  return (
    id: j['request_id'] as String,
    inRange: j['pharmacies_in_range'] as int
  );
}

Future<RequestState> fetchRequest(String id) async {
  final res = await http
      .get(Uri.parse('$apiBase/requests/$id'), headers: _headers())
      .timeout(_timeout);
  await _ensure(res, 200);
  return RequestState.fromJson(jsonDecode(res.body));
}