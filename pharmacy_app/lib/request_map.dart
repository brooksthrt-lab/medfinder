import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';

class RequestMapScreen extends StatelessWidget {
  final IncomingRequest request;
  const RequestMapScreen({super.key, required this.request});

  @override
  Widget build(BuildContext context) {
    final patient = LatLng(request.approxLat, request.approxLng);
    final me = LatLng(request.pharmacyLat, request.pharmacyLng);

    return Scaffold(
      appBar: AppBar(title: Text(request.title)),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              options: MapOptions(
                initialCameraFit: CameraFit.coordinates(
                  coordinates: [patient, me],
                  padding: const EdgeInsets.all(72),
                  maxZoom: 16,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.pharmacy_app',
                ),
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: patient,
                      radius: 500,
                      useRadiusInMeter: true,
                      color: Colors.orange.withValues(alpha: 0.25),
                      borderColor: Colors.orange,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: me,
                      width: 44,
                      height: 44,
                      child: const Icon(Icons.local_pharmacy,
                          color: Colors.teal, size: 36),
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
            padding: EdgeInsets.all(12),
            child: Text(
              'Orange circle = approximate patient area. '
              'The exact location stays private.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}