import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'main.dart';

Future<void> signOut(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('pharmacy_id');
  if (!context.mounted) return;
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => const StartScreen()),
    (_) => false,
  );
}

class GateScreen extends StatefulWidget {
  final String pharmacyId;
  const GateScreen({super.key, required this.pharmacyId});

  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  Timer? _timer;
  String? _name;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final info = await fetchPharmacyInfo(widget.pharmacyId);
      if (!mounted) return;
      if (info.status == 'approved') {
        _timer?.cancel();
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => InboxScreen(
              pharmacy: Pharmacy(widget.pharmacyId, info.name),
            ),
          ),
        );
        return;
      }
      setState(() {
        _name = info.name;
        _status = info.status;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    String message;
    if (_error != null) {
      message = 'Cannot check your status\n$_error';
    } else if (_status == 'suspended') {
      message = '${_name ?? 'This pharmacy'} has been suspended.\n'
          'Please contact MedFinder support.';
    } else if (_status == 'pending') {
      message = '${_name ?? 'Your pharmacy'} is waiting for approval.\n'
          'We will open your inbox as soon as it is approved.';
    } else {
      message = 'Checking your status...';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('MedFinder Pharmacy')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_status == 'pending' || (_status == null && _error == null))
                const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => signOut(context),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}