import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'gate.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _license = TextEditingController();
  final _address = TextEditingController();
  LatLng? _pos;
  bool _sending = false;
  String? _locationError;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _license.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final okForm = _form.currentState!.validate();
    setState(() => _locationError =
        _pos == null ? 'Tap the map to mark your pharmacy' : null);
    if (!okForm || _pos == null || _sending) return;

    setState(() => _sending = true);
    try {
      final id = await registerPharmacy(
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        license: _license.text.trim(),
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        lng: _pos!.longitude,
        lat: _pos!.latitude,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pharmacy_id', id);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => GateScreen(pharmacyId: id)),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not register: $e')));
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register your pharmacy')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Pharmacy name', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().length < 2)
                  ? 'Enter the pharmacy name'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Phone (e.g. +2519...)',
                  border: OutlineInputBorder()),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (!RegExp(r'^\+?\d{9,14}$').hasMatch(t)) {
                  return 'Enter a valid phone number';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _license,
              decoration: const InputDecoration(
                  labelText: 'License number', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? 'Enter your license number'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(
                  labelText: 'Address or landmark (optional)',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            const Text('Tap the map where your pharmacy is:'),
            const SizedBox(height: 8),
            SizedBox(
              height: 260,
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: const LatLng(9.0100, 38.7610),
                  initialZoom: 13,
                  onTap: (_, p) => setState(() => _pos = p),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.pharmacy_app',
                  ),
                  if (_pos != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _pos!,
                          width: 44,
                          height: 44,
                          alignment: Alignment.topCenter,
                          child: const Icon(Icons.location_on,
                              color: Colors.teal, size: 44),
                        ),
                      ],
                    ),
                  RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
            if (_locationError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_locationError!,
                    style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _sending ? null : _submit,
              child: Text(_sending ? 'Sending...' : 'Register'),
            ),
          ],
        ),
      ),
    );
  }
}