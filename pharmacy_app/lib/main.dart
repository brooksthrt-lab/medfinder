import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'request_map.dart';
import 'history.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'gate.dart';
import 'register.dart';

void main() => runApp(const PharmacyApp());

class PharmacyApp extends StatelessWidget {
  const PharmacyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MedFinder Pharmacy',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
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
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('pharmacy_id');
    if (!mounted) return;
    if (id != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => GateScreen(pharmacyId: id)),
      );
    } else {
      setState(() => _checked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('MedFinder Pharmacy')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.local_pharmacy, size: 64, color: Colors.teal),
              const SizedBox(height: 16),
              const Text('Get requests from patients near you',
                  textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                ),
                child: const Text('Register my pharmacy'),
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PickerScreen()),
                ),
                child: const Text('Developer: choose a test pharmacy'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Temporary "who am I" screen until real login exists.
class PickerScreen extends StatefulWidget {
  const PickerScreen({super.key});

  @override
  State<PickerScreen> createState() => _PickerScreenState();
}

class _PickerScreenState extends State<PickerScreen> {
  late Future<List<Pharmacy>> _pharmacies = fetchPharmacies();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose your pharmacy (test)')),
      body: FutureBuilder<List<Pharmacy>>(
        future: _pharmacies,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Cannot reach the server\n${snap.error}',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () =>
                        setState(() => _pharmacies = fetchPharmacies()),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          return ListView(
            children: [
              for (final p in snap.data!)
                ListTile(
                  leading: const Icon(Icons.local_pharmacy),
                  title: Text(p.name),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => InboxScreen(pharmacy: p)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class InboxScreen extends StatefulWidget {
  final Pharmacy pharmacy;
  const InboxScreen({super.key, required this.pharmacy});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  List<IncomingRequest>? _items;
  String? _error;
  Timer? _timer;
  bool? _isOpen;

  @override
  void initState() {
    super.initState();
    _load();
    _loadStatus();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

    Future<void> _loadStatus() async {
    try {
      final open = await fetchIsOpen(widget.pharmacy.id);
      if (!mounted) return;
      setState(() => _isOpen = open);
    } catch (_) {
      // The inbox view already shows connection problems.
    }
  }

  Future<void> _toggle(bool value) async {
    final previous = _isOpen;
    setState(() => _isOpen = value);
    try {
      await setIsOpen(widget.pharmacy.id, value);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isOpen = previous);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not change status: $e')));
    }
  }

  Future<void> _load() async {
    try {
      final items = await fetchInbox(widget.pharmacy.id);
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  Future<double?> _askPrice(IncomingRequest r) {
    final controller = TextEditingController();
    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Price for ${r.medicine}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Price', suffixText: 'birr'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(controller.text.trim());
              if (v != null && v > 0) Navigator.pop(ctx, v);
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }

  Future<void> _reply(IncomingRequest r, bool available) async {
    double? price;
    if (available) {
      price = await _askPrice(r);
      if (price == null) return;
    }
    try {
      await sendReply(r.id, widget.pharmacy.id, available, price);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Reply sent')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not send: $e')));
    }
    await _load();
  }

  String _distance(int m) =>
      m < 1000 ? '$m m' : '${(m / 1000).toStringAsFixed(1)} km';

  @override
  Widget build(BuildContext context) {
    final items = _items;
    Widget body;
    if (items == null && _error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Cannot reach the server\n$_error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
                    children: [
            if (_isOpen == false)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('You are closed. New requests are paused.',
                    style: TextStyle(color: Colors.orange)),
              ),
            if (_error != null)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Connection problem, showing last known requests',
                    style: TextStyle(color: Colors.red)),
              ),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: Text('No new requests')),
              ),
            for (final r in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                                            Text(r.title,
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                          '${_distance(r.distanceM)} away \u00b7 '
                          '${r.expiresAt.difference(DateTime.now()).inMinutes} min left'),
                      TextButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => RequestMapScreen(request: r)),
                        ),
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('See area on map'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: () => _reply(r, true),
                              child: const Text('Yes, we have it'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _reply(r, false),
                              child: const Text('No'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    }

            return Scaffold(
      appBar: AppBar(
        title: Text(widget.pharmacy.name),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => signOut(context),
          ),
          IconButton(
            tooltip: 'My replies',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => HistoryScreen(pharmacy: widget.pharmacy)),
            ),
          ),
          if (_isOpen != null) ...[
            Text(_isOpen! ? 'Open' : 'Closed'),
            Switch(value: _isOpen!, onChanged: _toggle),
            const SizedBox(width: 8),
          ],
        ],
      ),
      body: body,
    );
  }
}