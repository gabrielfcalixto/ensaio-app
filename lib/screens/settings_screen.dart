import 'package:flutter/material.dart';

import '../api.dart';
import '../settings.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  const SettingsScreen({super.key, required this.settings});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _url = TextEditingController(text: widget.settings.baseUrl);
  late final _key = TextEditingController(text: widget.settings.apiKey);
  String? _status;
  bool _testing = false;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = null;
    });
    try {
      final ok = await ApiClient(baseUrl: _url.text.trim(), apiKey: _key.text.trim()).health();
      _status = ok ? 'Conectado' : 'O servidor respondeu com erro';
    } catch (e) {
      _status = 'Sem conexão: $e';
    }
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _save() async {
    await widget.settings.save(baseUrl: _url.text, apiKey: _key.text);
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Servidor')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Endereço', hintText: 'http://192.168.0.10:8000'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _key,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'API key (opcional)'),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              OutlinedButton(onPressed: _testing ? null : _test, child: const Text('Testar')),
              const SizedBox(width: 12),
              FilledButton(onPressed: _save, child: const Text('Salvar')),
            ],
          ),
          if (_status != null) ...[
            const SizedBox(height: 16),
            Text(_status!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
