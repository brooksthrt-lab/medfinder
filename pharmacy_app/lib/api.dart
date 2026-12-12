import 'dart:convert';

import 'package:http/http.dart' as http;

const apiBase = 'http://127.0.0.1:8000';
const _timeout = Duration(seconds: 8);

class Pharmacy {
  final String id;
  final String name;
  Pharmacy(this.id, this.name);
}

class IncomingRequest {
  final String id;
  final String medicine;
  final String? strength;
  final String? form;
  final int distanceM;
  final DateTime expiresAt;
  final double approxLng;
  final double approxLat;
  final double pharmacyLng;
  final double pharmacyLat;

  IncomingRequest.fromJson(Map<String, dynamic> j)
      : id = j['request_id'],
        medicine = j['medicine'],
        strength = j['strength'],
        form = j['form'],
        distanceM = j['distance_m'],
        expiresAt = DateTime.parse(j['expires_at']),
        approxLng = (j['approx_lng'] as num).toDouble(),
        approxLat = (j['approx_lat'] as num).toDouble(),
        pharmacyLng = (j['pharmacy_lng'] as num).toDouble(),
        pharmacyLat = (j['pharmacy_lat'] as num).toDouble();

  String get title =>
      [medicine, strength, form].where((s) => s != null).join(' ');
}

String _detail(http.Response res) {
  try {
    final d = jsonDecode(res.body)['detail'];
    if (d is String) return d;
  } catch (_) {}
  return 'Server replied ${res.statusCode}';
}

Future<List<Pharmacy>> fetchPharmacies() async {
  final res = await http.get(Uri.parse('$apiBase/pharmacies')).timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return (jsonDecode(res.body) as List)
      .map((j) => Pharmacy(j['id'], j['name']))
      .toList();
}

Future<List<IncomingRequest>> fetchInbox(String pharmacyId) async {
  final res = await http
      .get(Uri.parse('$apiBase/pharmacies/$pharmacyId/requests'))
      .timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return (jsonDecode(res.body) as List)
      .map((j) => IncomingRequest.fromJson(j))
      .toList();
}

Future<void> sendReply(
    String requestId, String pharmacyId, bool available, double? price) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/requests/$requestId/responses'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'pharmacy_id': pharmacyId,
          'available': available,
          'price_birr': price,
        }),
      )
      .timeout(_timeout);
  if (res.statusCode != 201) throw Exception(_detail(res));
}

Future<bool> fetchIsOpen(String pharmacyId) async {
  final res = await http
      .get(Uri.parse('$apiBase/pharmacies/$pharmacyId'))
      .timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return jsonDecode(res.body)['is_open'] as bool;
}

Future<void> setIsOpen(String pharmacyId, bool value) async {
  final res = await http
      .patch(
        Uri.parse('$apiBase/pharmacies/$pharmacyId/open'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'is_open': value}),
      )
      .timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
}

class HistoryItem {
  final String title;
  final bool available;
  final double? price;
  final DateTime repliedAt;
  final bool requestOpen;

  HistoryItem.fromJson(Map<String, dynamic> j)
      : title = [j['medicine'], j['strength'], j['form']]
            .where((s) => s != null)
            .join(' '),
        available = j['available'],
        price = (j['price_birr'] as num?)?.toDouble(),
        repliedAt = DateTime.parse(j['replied_at']),
        requestOpen = j['request_open'];
}

Future<List<HistoryItem>> fetchHistory(String pharmacyId) async {
  final res = await http
      .get(Uri.parse('$apiBase/pharmacies/$pharmacyId/history'))
      .timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  return (jsonDecode(res.body) as List)
      .map((j) => HistoryItem.fromJson(j))
      .toList();
}

Future<String> registerPharmacy({
  required String name,
  required String phone,
  required String license,
  String? address,
  required double lng,
  required double lat,
}) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/pharmacies/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': name,
          'phone': phone,
          'license_no': license,
          'address': address,
          'lng': lng,
          'lat': lat,
        }),
      )
      .timeout(_timeout);
  if (res.statusCode != 201) throw Exception(_detail(res));
  return jsonDecode(res.body)['pharmacy_id'] as String;
}

Future<({String name, String status})> fetchPharmacyInfo(String id) async {
  final res =
      await http.get(Uri.parse('$apiBase/pharmacies/$id')).timeout(_timeout);
  if (res.statusCode != 200) throw Exception(_detail(res));
  final j = jsonDecode(res.body);
  return (name: j['name'] as String, status: j['status'] as String);
}