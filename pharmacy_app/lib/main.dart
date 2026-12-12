import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBase = 'http://127.0.0.1:8000';

void main() => runApp(const PharmacyApp());

class PharmacyApp extends StatelessWidget {
  const PharmacyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MedFinder Pharmacy',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const StatusScreen(),
    );
  }
}

class StatusScreen extends StatefulWidget {
  const StatusScreen({super.key});

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen> {
  late Future<String> _status;

  @override
  void initState() {
    super.initState();
    _status = _check();
  }

  Future<String> _check() async {
    final res = await http
        .get(Uri.parse('$apiBase/health/db'))
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) {
      throw Exception('Server replied ${res.statusCode}');
    }
    final data = jsonDecode(res.body);
    return 'Database: ${data['database']}\nPostGIS: ${data['postgis']}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MedFinder Pharmacy')),
      body: Center(
        child: FutureBuilder<String>(
          future: _status,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const CircularProgressIndicator();
            }
            if (snapshot.hasError) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 12),
                  Text('Cannot reach the server\n${snapshot.error}',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() => _status = _check()),
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle, size: 48, color: Colors.green),
                const SizedBox(height: 12),
                Text(snapshot.data!, textAlign: TextAlign.center),
              ],
            );
          },
        ),
      ),
    );
  }
}