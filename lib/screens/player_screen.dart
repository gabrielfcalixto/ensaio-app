import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/stem_mixer.dart';
import '../audio/take_recorder.dart';
import '../models.dart';
import '../music/chords.dart';
import '../settings.dart';
import '../widgets/recording.dart';
import '../widgets/responsive.dart';

class PlayerScreen extends StatefulWidget {
  final AppSettings settings;
  final String songId;
  const PlayerScreen({super.key, required this.settings, required this.songId});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

enum _Rec { idle, countIn, recording, uploading }

class _PlayerScreenState extends State<PlayerScreen> {
  StemMixer? _mixer;
  String? _error;
  double? _dragging;

  // Gravação
  TakeRecorder? _recorder;
  _Rec _rec = _Rec.idle;
  int? _countIn;
  double _level = -160;
  Duration _recElapsed = Duration.zero;
  Duration _recStart = Duration.zero;
  int _preRollMs = 0;
  RecordOptions? _recOptions;
  StreamSubscription<double>? _levelSub;
  Timer? _recTimer;

  AppSettings get _settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Carrega (ou recarrega) a música e cria o mixer mantendo tom, velocidade e posição.
  Future<void> _load({Duration? at}) async {
    final old = _mixer;
    try {
      final song = await _settings.api.getSong(widget.songId);
      final mixer = StemMixer(
        api: _settings.api,
        song: song,
        quality: _settings.quality,
        hqPitch: _settings.hqPitch,
      );
      setState(() => _mixer = mixer);
      old?.dispose();
      await mixer.init(startSemitones: old?.semitones ?? 0, startSpeed: old?.speed ?? 1.0);
      if (at != null) await mixer.seek(at);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _recTimer?.cancel();
    _levelSub?.cancel();
    _recorder?.dispose();
    _mixer?.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------------------------------------------------------- gravação

  Future<void> _startRecordingFlow(StemMixer m) async {
    final opts = await showModalBottomSheet<RecordOptions>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RecordSetupSheet(
        takeNumber: m.song.takes.length + 1,
        inputLabel: _settings.inputDeviceLabel.isEmpty ? 'padrão do sistema' : _settings.inputDeviceLabel,
        changedTempoOrKey: m.semitones != 0 || m.speed != 1.0,
      ),
    );
    if (opts == null || !mounted) return;

    final recorder = _recorder ??= TakeRecorder(_settings);
    if (!await recorder.ensurePermission()) {
      _snack('Sem permissão para usar o microfone.');
      return;
    }

    await m.pause();
    // Com loop marcado, a gravação começa no início do loop
    _recStart = m.loopActive ? m.loopA! : m.position;
    await m.seek(_recStart);
    _recOptions = opts;

    if (opts.countIn) {
      final bpm = (m.song.analysis?.bpm ?? 100) * m.speed;
      final beat = Duration(milliseconds: (60000 / bpm).round());
      setState(() => _rec = _Rec.countIn);
      for (var i = 4; i >= 1; i--) {
        if (!mounted || _rec != _Rec.countIn) return;
        setState(() => _countIn = i);
        HapticFeedback.lightImpact();
        await Future.delayed(beat);
      }
      if (!mounted || _rec != _Rec.countIn) return;
    }

    try {
      await recorder.start();
    } catch (e) {
      setState(() => _rec = _Rec.idle);
      _snack('Não foi possível iniciar a gravação: $e');
      return;
    }
    // Tempo entre o gravador começar e a música começar: é descontado do início da gravação
    final preRoll = Stopwatch()..start();
    m.recording = true;
    m.play();
    _preRollMs = preRoll.elapsedMilliseconds;

    _levelSub = recorder.levels().listen((db) {
      if (mounted) setState(() => _level = db);
    });
    _recTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() => _recElapsed = recorder.elapsed);
    });
    setState(() {
      _rec = _Rec.recording;
      _countIn = null;
    });
  }

  void _resetRecUi() {
    _recTimer?.cancel();
    _levelSub?.cancel();
    _recTimer = null;
    _levelSub = null;
    _mixer?.recording = false;
    setState(() {
      _rec = _Rec.idle;
      _countIn = null;
      _level = -160;
      _recElapsed = Duration.zero;
    });
  }

  Future<void> _cancelRecording() async {
    final wasRecording = _rec == _Rec.recording;
    _resetRecUi();
    await _mixer?.pause();
    if (wasRecording) await _recorder?.cancel();
  }

  Future<void> _stopRecording(StemMixer m) async {
    final file = await _recorder!.stop();
    await m.pause();
    _recTimer?.cancel();
    _levelSub?.cancel();
    m.recording = false;
    if (file == null) {
      _resetRecUi();
      _snack('A gravação não gerou arquivo.');
      return;
    }
    setState(() => _rec = _Rec.uploading);
    try {
      final opts = _recOptions!;
      await _settings.api.uploadTake(
        m.song.id,
        file.path,
        name: opts.name,
        instrument: opts.instrument,
        offset: _recStart.inMilliseconds / 1000,
        latencyMs: _settings.latencyMs + _preRollMs,
        semitones: m.semitones,
        speed: m.speed,
      );
      await file.delete().catchError((_) => file);
      _resetRecUi();
      await _load(at: _recStart);
      _snack('Gravação salva: ${opts.name}');
    } catch (e) {
      _resetRecUi();
      _snack('Falha ao salvar a gravação: $e');
    }
  }

  Future<void> _deleteTake(StemMixer m, Take t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Excluir gravação'),
        content: Text('"${t.name}" será apagada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _settings.api.deleteTake(m.song.id, t.id);
      await _load(at: m.position);
    } catch (e) {
      _snack('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mixer = _mixer;
    if (_error != null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(_error!)));
    }
    if (mixer == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: mixer,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(mixer.song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Gravar por cima',
              icon: const Icon(Icons.mic_none),
              onPressed: _rec == _Rec.idle && !mixer.loading && mixer.error == null
                  ? () => _startRecordingFlow(mixer)
                  : null,
            ),
            PopupMenuButton<String>(
              tooltip: 'Modo ensaio',
              icon: const Icon(Icons.person_outline),
              onSelected: (v) {
                if (v == '_reset') {
                  mixer.resetMix();
                } else {
                  mixer.practiceWithout(v);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(enabled: false, child: Text('Tocar junto: tirar...')),
                for (final s in mixer.stems)
                  PopupMenuItem(value: s, child: Text(mixer.song.takeById(s)?.name ?? stemLabel(s))),
                const PopupMenuDivider(),
                const PopupMenuItem(value: '_reset', child: Text('Restaurar mix')),
              ],
            ),
          ],
        ),
        bottomNavigationBar: _rec == _Rec.idle
            ? null
            : RecordingBar(
                countIn: _countIn,
                elapsed: _recElapsed,
                level: _level,
                uploading: _rec == _Rec.uploading,
                onStop: () => _stopRecording(mixer),
                onCancel: _cancelRecording,
              ),
        body: mixer.error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(mixer.error!)))
            : _shortcuts(
                mixer,
                LayoutBuilder(builder: (context, c) {
                  // Durante a gravação, tom, velocidade e posição ficam travados
                  final locked = _rec != _Rec.idle;
                  Widget lock(Widget w) => IgnorePointer(
                        ignoring: locked,
                        child: AnimatedOpacity(
                          opacity: locked ? 0.4 : 1,
                          duration: const Duration(milliseconds: 150),
                          child: w,
                        ),
                      );
                  final main = <Widget>[
                    _ChordPanel(mixer: mixer),
                    const SizedBox(height: 20),
                    lock(_transport(context, mixer)),
                    const SizedBox(height: 12),
                    lock(_controls(context, mixer)),
                  ];
                  final stems = [
                    for (final s in mixer.stems)
                      _StemRow(
                        mixer: mixer,
                        stem: s,
                        label: mixer.song.takeById(s)?.name ?? stemLabel(s),
                        isTake: mixer.song.isTake(s),
                        onDelete: mixer.song.takeById(s) == null || _rec != _Rec.idle
                            ? null
                            : () => _deleteTake(mixer, mixer.song.takeById(s)!),
                      ),
                  ];

                  // Desktop/tablet largo: controles à esquerda, mixer à direita
                  if (c.maxWidth >= 980) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1240),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: ListView(padding: const EdgeInsets.fromLTRB(32, 8, 24, 32), children: main),
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(
                              flex: 2,
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(24, 8, 32, 32),
                                children: [
                                  Text('Mixer', style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 12),
                                  ...stems,
                                  const SizedBox(height: 24),
                                  _shortcutHelp(context),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return MaxWidth(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                      children: [
                        ...main,
                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        ...stems,
                      ],
                    ),
                  );
                }),
              ),
      ),
    );
  }

  /// Atalhos de teclado (desktop): espaço toca/pausa, setas navegam e mudam o tom,
  /// L marca o loop, Esc limpa o loop, [ e ] mudam a velocidade.
  Widget _shortcuts(StemMixer m, Widget child) {
    if (_rec != _Rec.idle) return child; // nada de atalhos durante a gravação
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => m.toggle(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => m.skip(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => m.skip(5),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => m.setSemitones(m.semitones + 1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => m.setSemitones(m.semitones - 1),
        const SingleActivator(LogicalKeyboardKey.keyL): m.markLoop,
        const SingleActivator(LogicalKeyboardKey.escape): m.clearLoop,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => m.setSpeed((m.speed - 0.05).clamp(0.5, 1.5)),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => m.setSpeed((m.speed + 0.05).clamp(0.5, 1.5)),
      },
      child: Focus(autofocus: true, child: child),
    );
  }

  Widget _shortcutHelp(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45));
    return Text(
      'Espaço  tocar/pausar\n'
      'Setas esquerda/direita  voltar/avançar 5 s\n'
      'Setas cima/baixo  tom\n'
      '[ e ]  velocidade\n'
      'L  marcar loop     Esc  limpar loop',
      style: style.copyWith(height: 1.7),
    );
  }

  Widget _transport(BuildContext context, StemMixer m) {
    final total = m.duration.inMilliseconds.toDouble();
    final value = (_dragging ?? m.position.inMilliseconds.toDouble()).clamp(0.0, total > 0 ? total : 1.0);
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    final accent = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            if (m.loopActive && total > 0)
              Positioned.fill(
                child: LayoutBuilder(builder: (_, c) {
                  const pad = 24.0;
                  final w = c.maxWidth - pad * 2;
                  final a = m.loopA!.inMilliseconds / total * w;
                  final b = m.loopB!.inMilliseconds / total * w;
                  return Stack(children: [
                    Positioned(
                      left: pad + a,
                      width: (b - a).clamp(2.0, w),
                      top: 18,
                      bottom: 18,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ]);
                }),
              ),
            Slider(
              value: value,
              max: total > 0 ? total : 1.0,
              onChanged: m.loading ? null : (v) => setState(() => _dragging = v),
              onChangeEnd: (v) {
                setState(() => _dragging = null);
                m.seek(Duration(milliseconds: v.round()));
              },
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            children: [
              Text(_fmt(Duration(milliseconds: value.round())), style: TextStyle(color: muted, fontSize: 12)),
              const Spacer(),
              Text(_fmt(m.duration), style: TextStyle(color: muted, fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(onPressed: () => m.skip(-5), icon: const Icon(Icons.replay_5)),
            const SizedBox(width: 16),
            IconButton.filled(
              iconSize: 36,
              onPressed: m.loading ? null : m.toggle,
              icon: m.loading
                  ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(m.playing ? Icons.pause : Icons.play_arrow),
            ),
            const SizedBox(width: 16),
            IconButton(onPressed: () => m.skip(5), icon: const Icon(Icons.forward_5)),
          ],
        ),
      ],
    );
  }

  Widget _controls(BuildContext context, StemMixer m) {
    final key = m.song.analysis?.key.name;
    final loopLabel = m.loopActive
        ? 'Loop ${_fmt(m.loopA!)}–${_fmt(m.loopB!)}'
        : m.loopA != null
            ? 'Marcar fim'
            : 'Marcar loop';

    return Column(
      children: [
        _LabeledRow(
          label: 'Tom',
          trailing: Text(
            key == null
                ? (m.semitones == 0 ? 'Original' : '${m.semitones > 0 ? '+' : ''}${m.semitones}')
                : '${transposeKey(key, m.semitones)}  (${m.semitones > 0 ? '+' : ''}${m.semitones})',
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: m.loading || m.semitones <= -6 ? null : () => m.setSemitones(m.semitones - 1),
                icon: const Icon(Icons.remove),
              ),
              TextButton(onPressed: m.semitones == 0 ? null : () => m.setSemitones(0), child: const Text('Zerar')),
              IconButton(
                onPressed: m.loading || m.semitones >= 6 ? null : () => m.setSemitones(m.semitones + 1),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        _LabeledRow(
          label: 'Velocidade',
          trailing: Text(
            m.song.analysis == null
                ? '${(m.speed * 100).round()}%'
                : '${(m.speed * 100).round()}%  ·  ${(m.song.analysis!.bpm * m.speed).round()} BPM',
          ),
          child: Slider(
            value: m.speed,
            min: 0.5,
            max: 1.5,
            divisions: 20,
            onChanged: (v) => m.setSpeed(v),
          ),
        ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: m.markLoop,
              icon: const Icon(Icons.repeat, size: 18),
              label: Text(loopLabel),
            ),
            const SizedBox(width: 8),
            if (m.loopA != null) TextButton(onPressed: m.clearLoop, child: const Text('Limpar')),
          ],
        ),
      ],
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// Acorde atual em destaque, com os próximos ao lado, já transpostos.
class _ChordPanel extends StatelessWidget {
  final StemMixer mixer;
  const _ChordPanel({required this.mixer});

  @override
  Widget build(BuildContext context) {
    final a = mixer.song.analysis;
    final scheme = Theme.of(context).colorScheme;
    if (a == null || a.chords.isEmpty) {
      return const SizedBox(height: 120, child: Center(child: Text('Sem acordes detectados')));
    }
    final flats = prefersFlats(transposeKey(a.key.name, mixer.semitones));
    String name(ChordSegment c) => transposeChord(c.chord, mixer.semitones, flats: flats);

    final secs = mixer.position.inMilliseconds / 1000;
    var i = a.chordIndexAt(secs);
    if (i < 0) i = secs < a.chords.first.start ? 0 : a.chords.length - 1;
    final current = a.chords[i];
    final upcoming = a.chords.skip(i + 1).where((c) => c.chord != 'N').take(3).toList();

    return Container(
      height: 140,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Acorde', style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.5), fontSize: 12)),
                Text(
                  current.chord == 'N' ? '—' : name(current),
                  style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w600, height: 1.1),
                ),
              ],
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final c in upcoming)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(name(c), style: TextStyle(fontSize: 18, color: scheme.onSurface.withValues(alpha: 0.55))),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StemRow extends StatelessWidget {
  final StemMixer mixer;
  final String stem;
  final String label;
  final bool isTake;
  final VoidCallback? onDelete;
  const _StemRow({
    required this.mixer,
    required this.stem,
    required this.label,
    this.isTake = false,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMuted = mixer.muted.contains(stem);
    final isSolo = mixer.solo.contains(stem);
    final audible = mixer.effectiveVolume(stem) > 0;

    Widget chip(String label, bool on, VoidCallback onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? scheme.primary : Colors.transparent,
              border: Border.all(color: on ? scheme.primary : scheme.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: on ? scheme.onPrimary : scheme.onSurface),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Row(
              children: [
                if (isTake) ...[
                  Icon(Icons.mic_none, size: 14, color: scheme.primary),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: audible ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.35)),
                  ),
                ),
              ],
            ),
          ),
          chip('M', isMuted, () => mixer.toggleMute(stem)),
          const SizedBox(width: 6),
          chip('S', isSolo, () => mixer.toggleSolo(stem)),
          Expanded(
            child: Slider(
              value: mixer.volumes[stem]!,
              onChanged: (v) => mixer.setVolume(stem, v),
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Excluir gravação',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}

class _LabeledRow extends StatelessWidget {
  final String label;
  final Widget trailing;
  final Widget child;
  const _LabeledRow({required this.label, required this.trailing, required this.child});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(label, style: TextStyle(color: muted)),
              const Spacer(),
              DefaultTextStyle.merge(style: const TextStyle(fontSize: 13), child: trailing),
            ],
          ),
          child,
        ],
      ),
    );
  }
}
