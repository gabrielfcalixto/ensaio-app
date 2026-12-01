import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../audio/take_recorder.dart';
import '../settings.dart';
import '../widgets/recording.dart';
import '../widgets/responsive.dart';
import '../widgets/studio.dart';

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
      final fallback =
          'Ideia ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} '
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = _elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    final recording = _state == _State.recording;
    final reviewing = _state == _State.review || _state == _State.uploading;
    final input =
        widget.settings.inputDeviceLabel.isEmpty ? 'Padrão do sistema' : widget.settings.inputDeviceLabel;

    return Scaffold(
      appBar: AppBar(title: const Text('Gravar ideia')),
      body: SafeArea(
        child: MaxWidth(
          width: 540,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: StudioPanel(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: StudioIcon(
                    icon: Icons.mic_none_rounded,
                    color: recording ? colors.error : colors.primary,
                    size: 52,
                  )),
                  const SizedBox(height: 14),
                  Text(
                    '$minutes:$seconds',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: recording ? colors.error : colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 14),
                  LevelMeter(dbfs: _level),
                  const SizedBox(height: 10),
                  Text(
                    '$input · ${widget.settings.recordChannels == 1 ? 'Mono' : 'Estéreo'}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 26),
                  if (reviewing) ...[
                    TextField(
                      controller: _title,
                      decoration: const InputDecoration(labelText: 'Nome da ideia (opcional)'),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: _state == _State.uploading ? null : _discard,
                          child: const Text('Descartar'),
                        ),
                        FilledButton(
                          onPressed: _state == _State.uploading ? null : _save,
                          child: Text(_state == _State.uploading ? 'Enviando' : 'Salvar'),
                        ),
                      ],
                    ),
                  ] else
                    Center(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.error,
                          foregroundColor: const Color(0xFF34100D),
                        ),
                        onPressed: recording ? _stop : _start,
                        icon: Icon(recording ? Icons.stop_rounded : Icons.fiber_manual_record, size: 19),
                        label: Text(recording ? 'Parar gravação' : 'Gravar'),
                      ),
                    ),
                  if (!reviewing && !recording) ...[
                    const SizedBox(height: 18),
                    Text(
                      'A ideia aparece na biblioteca com BPM, tom e acordes detectados.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
