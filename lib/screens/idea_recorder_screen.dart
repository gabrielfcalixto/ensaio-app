import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../audio/take_recorder.dart';
import '../settings.dart';
import '../widgets/recording.dart';
import '../widgets/responsive.dart';

/// Grava uma ideia (voz, violão, riff...) do zero. Ela vira uma música na biblioteca,
/// sem separação de faixas, mas com BPM, tom e acordes detectados, e pode receber
/// outras gravações por cima.
class IdeaRecorderScreen extends StatefulWidget {
  final AppSettings settings;
  const IdeaRecorderScreen({super.key, required this.settings});

  @override
  State<IdeaRecorderScreen> createState() => _IdeaRecorderScreenState();
}

enum _State { ready, recording, review, uploading }

class _IdeaRecorderScreenState extends State<IdeaRecorderScreen> {
  late final TakeRecorder _rec = TakeRecorder(widget.settings);
  final _title = TextEditingController();
  _State _state = _State.ready;
  double _level = -160;
  Duration _elapsed = Duration.zero;
  File? _file;
  StreamSubscription<double>? _levelSub;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _levelSub?.cancel();
    if (_state == _State.recording) _rec.cancel();
    _rec.dispose();
    _title.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _start() async {
    if (!await _rec.ensurePermission()) {
      _snack('Sem permissão para usar o microfone.');
      return;
    }
    try {
      await _rec.start();
    } catch (e) {
      _snack('Não foi possível iniciar a gravação: $e');
      return;
    }
    _levelSub = _rec.levels().listen((db) {
      if (mounted) setState(() => _level = db);
    });
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() => _elapsed = _rec.elapsed);
    });
    setState(() => _state = _State.recording);
  }

  Future<void> _stop() async {
    _timer?.cancel();
    _levelSub?.cancel();
    final f = await _rec.stop();
    setState(() {
      _file = f;
      _level = -160;
      _state = f == null ? _State.ready : _State.review;
    });
    if (f == null) _snack('A gravação não gerou arquivo.');
  }

  Future<void> _discard() async {
    await _file?.delete().catchError((_) => _file!);
    setState(() {
      _file = null;
      _elapsed = Duration.zero;
      _state = _State.ready;
    });
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    setState(() => _state = _State.uploading);
    try {
      final now = DateTime.now();
      final fallback = 'Ideia ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      await widget.settings.api.upload(
        f.path,
        title: _title.text.trim().isEmpty ? fallback : _title.text.trim(),
        separate: false,
      );
      await f.delete().catchError((_) => f);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _state = _State.review);
      _snack('Falha ao enviar: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.55);
    final m = _elapsed.inMinutes;
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    final recording = _state == _State.recording;
    final input = widget.settings.inputDeviceLabel.isEmpty ? 'padrão do sistema' : widget.settings.inputDeviceLabel;

    return Scaffold(
      appBar: AppBar(title: const Text('Gravar ideia')),
      body: MaxWidth(
        width: 520,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Text(
                '$m:$s',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w300,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 24),
              LevelMeter(dbfs: _level),
              const SizedBox(height: 8),
              Text('Entrada: $input  ·  ${widget.settings.recordChannels == 1 ? 'mono' : 'estéreo'}',
                  textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 40),
              if (_state == _State.ready || recording)
                Center(
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        backgroundColor: const Color(0xFFE5484D),
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: recording ? _stop : _start,
                      child: Icon(recording ? Icons.stop : Icons.fiber_manual_record, size: 36, color: Colors.white),
                    ),
                  ),
                ),
              if (_state == _State.review || _state == _State.uploading) ...[
                TextField(
                  controller: _title,
                  decoration: const InputDecoration(labelText: 'Nome da ideia (opcional)'),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _state == _State.uploading ? null : _discard,
                        child: const Text('Descartar'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _state == _State.uploading ? null : _save,
                        child: Text(_state == _State.uploading ? 'Enviando' : 'Salvar'),
                      ),
                    ),
                  ],
                ),
              ],
              const Spacer(flex: 2),
              Text(
                'A ideia vai para a biblioteca com BPM, tom e acordes detectados. '
                'Depois dá para gravar outras partes por cima dela.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
