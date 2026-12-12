import 'dart:convert';

import 'package:http/http.dart' as http;

const apiBase = 'http://127.0.0.1:8000';
const _timeout = Duration(seconds: 8);
// TEMPORARY stand-in for login.
const tempPhone = '+251911000111';

String _detail(http.Response res) {
  try {
    final d = jsonDecode(res.body)['detail'];
    if (d is String) return d;
  } catch (_) {}
  return 'Server replied ${res.statusCode}';
}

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
  final res = await http.get(uri).timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return (jsonDecode(res.body) as List)
      .map((j) => Medicine.fromJson(j))
      .toList();
}

Future<({String id, int inRange})> createRequest(
    String medicineId, double lng, double lat) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/requests'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'phone': tempPhone,
          'medicine_id': medicineId,
          'lng': lng,
          'lat': lat,
          'radius_m': 3000,
        }),
      )
      .timeout(_timeout);
  if (res.statusCode != 201) throw Exception(_detail(res));
  final j = jsonDecode(res.body);
  return (id: j['request_id'] as String, inRange: j['pharmacies_in_range'] as int);
}

Future<RequestState> fetchRequest(String id) async {
  final res =
      await http.get(Uri.parse('$apiBase/requests/$id')).timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return RequestState.fromJson(jsonDecode(res.body));
}