import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';

class RequestScreen extends StatefulWidget {
  final String requestId;
  final String title;
  final LatLng position;
  final int asked;

  const RequestScreen({
    super.key,
    required this.requestId,
    required this.title,
    required this.position,
    required this.asked,
  });

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  RequestState? _state;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await fetchRequest(widget.requestId);
      if (!mounted) return;
      setState(() {
        _state = s;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  String _distance(int m) =>
      m < 1000 ? '$m m' : '${(m / 1000).toStringAsFixed(1)} km';

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final replies = s?.replies ?? [];
    final ended = s != null &&
        (s.status != 'open' || s.expiresAt.isBefore(DateTime.now()));
    final minutes = s == null
        ? null
        : s.expiresAt.difference(DateTime.now()).inMinutes;

    String header;
    if (widget.asked == 0) {
      header = 'No open pharmacies in range right now.';
    } else if (ended) {
      header = 'This request has ended.';
    } else {
      header = 'Asked ${widget.asked} pharmacies nearby'
          '${minutes != null ? ' \u00b7 $minutes min left' : ''}';
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          SizedBox(
            height: 260,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: widget.position,
                initialZoom: 14,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.patient_app',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: widget.position,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: const Icon(Icons.person_pin_circle,
                          color: Colors.indigo, size: 44),
                    ),
                    for (final r in replies)
                      Marker(
                        point: LatLng(r.lat, r.lng),
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.local_pharmacy,
                          color: r.available ? Colors.green : Colors.grey,
                          size: 32,
                        ),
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
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(header, style: Theme.of(context).textTheme.titleSmall),
          ),
          if (_error != null)
            const Text('Connection problem, retrying...',
                style: TextStyle(color: Colors.red)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                if (replies.isEmpty && !ended && widget.asked > 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 24),
                    child: Column(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Waiting for pharmacies to reply...'),
                      ],
                    ),
                  ),
                for (final r in replies)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        r.available ? Icons.check_circle : Icons.cancel,
                        color: r.available ? Colors.green : Colors.grey,
                      ),
                      title: Text(r.name),
                      subtitle: Text(r.available
                          ? '${r.price?.toStringAsFixed(0)} birr \u00b7 '
                              '${_distance(r.distanceM)} away'
                              '${r.address != null ? '\n${r.address}' : ''}'
                              '\n${r.phone}'
                          : 'Does not have it'),
                      isThreeLine: r.available,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}