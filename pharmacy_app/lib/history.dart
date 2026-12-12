import 'package:flutter/material.dart';

import 'api.dart';

class HistoryScreen extends StatefulWidget {
  final Pharmacy pharmacy;
  const HistoryScreen({super.key, required this.pharmacy});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<HistoryItem>> _future = fetchHistory(widget.pharmacy.id);

  Future<void> _refresh() async {
    setState(() => _future = fetchHistory(widget.pharmacy.id));
    await _future.catchError((_) => <HistoryItem>[]);
  }

  String _when(DateTime t) {
    final l = t.toLocal();
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    return '${l.day}/${l.month} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My replies')),
      body: FutureBuilder<List<HistoryItem>>(
        future: _future,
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
                      onPressed: _refresh, child: const Text('Retry')),
                ],
              ),
            );
          }
          final items = snap.data!;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Center(child: Text('No replies yet')),
                  ),
                for (final h in items)
                  ListTile(
                    leading: Icon(
                      h.available ? Icons.check_circle : Icons.cancel,
                      color: h.available ? Colors.green : Colors.grey,
                    ),
                    title: Text(h.title),
                    subtitle: Text(
                      '${h.available ? "Have it \u00b7 ${h.price?.toStringAsFixed(0)} birr" : "Not available"}'
                      ' \u00b7 ${_when(h.repliedAt)}',
                    ),
                    trailing: Text(
                      h.requestOpen ? 'Open' : 'Ended',
                      style: TextStyle(
                        color: h.requestOpen ? Colors.teal : Colors.grey,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}