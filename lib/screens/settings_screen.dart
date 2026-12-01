import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../api.dart';
import '../audio/take_recorder.dart';
import '../settings.dart';
import '../widgets/responsive.dart';
import '../widgets/studio.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  const SettingsScreen({super.key, required this.settings});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings get s => widget.settings;
  late final _url = TextEditingController(text: s.baseUrl);
  late final _key = TextEditingController(text: s.apiKey);
  late final _latency = TextEditingController(text: '${s.latencyMs}');
  late String _quality = s.quality;
  late bool _hqPitch = s.hqPitch;
  late int _channels = s.recordChannels;
  late String _deviceId = s.inputDeviceId;
  List<InputDevice> _devices = const [];
  String? _status;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    TakeRecorder.inputDevices().then((d) {
      if (mounted) setState(() => _devices = d);
    });
  }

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
    String label = '';
    for (final d in _devices) {
      if (d.id == _deviceId) label = d.label;
    }
    await s.save(
      baseUrl: _url.text,
      apiKey: _key.text,
      quality: _quality,
      hqPitch: _hqPitch,
      latencyMs: int.tryParse(_latency.text.trim()) ?? 0,
      inputDeviceId: _deviceId,
      inputDeviceLabel: _deviceId.isEmpty ? '' : label,
      recordChannels: _channels,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _latency.dispose();
    super.dispose();
  }

  Widget _section(IconData icon, String title, List<Widget> fields) => StudioPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                StudioIcon(icon: icon, color: Theme.of(context).colorScheme.primary, size: 34),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 16),
            ...fields,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    final deviceKnown = _deviceId.isEmpty || _devices.any((d) => d.id == _deviceId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton(onPressed: _save, child: const Text('Salvar')),
          ),
        ],
      ),
      body: MaxWidth(
        width: 700,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _section(Icons.dns_outlined, 'Servidor', [
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration:
                    const InputDecoration(labelText: 'Endereço', hintText: 'http://192.168.0.10:8000'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'API key (opcional)'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _testing ? null : _test,
                    child: Text(_testing ? 'Testando...' : 'Testar conexão'),
                  ),
                  if (_status != null) Text(_status!, style: muted),
                ],
              ),
            ]),
            const SizedBox(height: 14),
            _section(Icons.headphones_rounded, 'Qualidade do áudio', [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'hifi', label: Text('Hi-fi')),
                  ButtonSegment(value: 'standard', label: Text('Econômico')),
                ],
                selected: {_quality},
                onSelectionChanged: (v) => setState(() => _quality = v.first),
              ),
              const SizedBox(height: 8),
              Text(
                _quality == 'hifi'
                    ? 'FLAC 24 bits / 44,1 kHz, sem perda. Cerca de 4 vezes mais dados. Melhor no Wi-Fi.'
                    : 'AAC 256 kbps. Quase indistinguível em fone comum e economiza dados móveis.',
                style: muted,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tom em alta qualidade'),
                subtitle: Text(
                  'O servidor transpõe as faixas (Signalsmith) em vez do player. Soa mais natural, '
                  'mas cada mudança de tom leva alguns segundos para carregar.',
                  style: muted,
                ),
                value: _hqPitch,
                onChanged: (v) => setState(() => _hqPitch = v),
              ),
            ]),
            const SizedBox(height: 14),
            _section(Icons.mic_none_rounded, 'Gravação', [
              DropdownButtonFormField<String>(
                value: deviceKnown ? _deviceId : '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Entrada'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Padrão do sistema')),
                  for (final d in _devices)
                    DropdownMenuItem(value: d.id, child: Text(d.label, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _deviceId = v ?? ''),
              ),
              const SizedBox(height: 4),
              Text('Interface de áudio, microfone USB ou o microfone do aparelho.', style: muted),
              const SizedBox(height: 16),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Mono')),
                  ButtonSegment(value: 2, label: Text('Estéreo')),
                ],
                selected: {_channels},
                onSelectionChanged: (v) => setState(() => _channels = v.first),
              ),
              const SizedBox(height: 4),
              Text('Mono para voz ou instrumento em uma entrada. Estéreo para teclado ou dois microfones.',
                  style: muted),
              const SizedBox(height: 16),
              TextField(
                controller: _latency,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Compensação de latência (ms)', suffixText: 'ms'),
              ),
              const SizedBox(height: 4),
              Text(
                'Se as gravações ficarem atrasadas em relação à música, aumente este valor. '
                'Valores comuns: 0 a 30 ms em interface de áudio no PC, 80 a 200 ms em celular '
                'Android, 20 a 60 ms em iPhone. Fone Bluetooth adiciona 150 ms ou mais: prefira fone com fio.',
                style: muted,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
