import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'login.dart';
import 'request_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();

void main() {
  onSessionExpired = () {
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const PhoneScreen()),
      (_) => false,
    );
  };
  runApp(const PatientApp());
}

class PatientApp extends StatelessWidget {
  const PatientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MedFinder',
      navigatorKey: navigatorKey,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const StartScreen(),
    );
  }
}

class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  @override
  void initState() {
    super.initState();
    loadSession().then((hasToken) {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => hasToken ? const HomeScreen() : const PhoneScreen(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  LatLng _pos = const LatLng(8.9917, 38.7823);
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Medicine> _results = [];
  bool _loading = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 2) {
      setState(() {
        _results = [];
        _error = null;
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _loading = true);
      try {
        final r = await searchMedicines(q);
        if (!mounted || _controller.text.trim() != q) return;
        setState(() {
          _results = r;
          _error = null;
          _loading = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    });
  }

  Future<void> _request(Medicine m) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final created = await createRequest(m.id, _pos.longitude, _pos.latitude);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RequestScreen(
            requestId: created.id,
            title: m.title,
            position: _pos,
            asked: created.inRange,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send request: ${errorText(e)}')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MedFinder'),
        actions: [
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout),
            onPressed: () => logout(context),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 240,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: _pos,
                initialZoom: 14,
                onTap: (_, point) => setState(() => _pos = point),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.patient_app',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _pos,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: const Icon(Icons.person_pin_circle,
                          color: Colors.indigo, size: 44),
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
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Tap the map to set where you are'),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Which medicine do you need?',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Search failed: $_error',
                  style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: ListView(
              children: [
                for (final m in _results)
                  ListTile(
                    leading: const Icon(Icons.medication),
                    title: Text(m.title),
                    subtitle: const Text('Tap to ask nearby pharmacies'),
                    enabled: !_sending,
                    onTap: () => _request(m),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}