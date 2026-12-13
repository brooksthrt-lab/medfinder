import 'package:flutter/material.dart';

import 'api.dart';
import 'main.dart';

Future<void> logout(BuildContext context) async {
  await clearSession();
  if (!context.mounted) return;
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => const PhoneScreen()),
    (_) => false,
  );
}

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key});

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final _phone = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final phone = _phone.text.trim();
    if (!RegExp(r'^\+?[\d\s\-]{9,16}$').hasMatch(phone)) {
      setState(() => _error = 'Enter a valid phone number');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await requestCode(phone);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CodeScreen(phone: phone)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MedFinder')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.medication, size: 64, color: Colors.indigo),
            const SizedBox(height: 16),
            const Text('Find your medicine at pharmacies near you',
                textAlign: TextAlign.center),
            const SizedBox(height: 24),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                labelText: 'Phone number',
                hintText: '09...',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _sending ? null : _send,
                child: Text(_sending ? 'Sending...' : 'Send me a code'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CodeScreen extends StatefulWidget {
  final String phone;
  const CodeScreen({super.key, required this.phone});

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 6-digit code');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await verifyCode(widget.phone, code);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorText(e);
        _busy = false;
      });
    }
  }

  Future<void> _resend() async {
    try {
      await requestCode(widget.phone);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('New code sent')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Enter the code')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('We sent a 6-digit code to ${widget.phone}',
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            const Text(
              'Development: the code is printed in the server terminal '
              '(or is 123456 when DEV_CODE is set).',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              autofocus: true,
              onSubmitted: (_) => _verify(),
              decoration: InputDecoration(
                labelText: 'Code',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _verify,
                child: Text(_busy ? 'Checking...' : 'Log in'),
              ),
            ),
            TextButton(onPressed: _resend, child: const Text('Send a new code')),
          ],
        ),
      ),
    );
  }
}