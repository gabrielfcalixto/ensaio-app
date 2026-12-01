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
import '../widgets/studio.dart';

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
  bool _loadingSong = false;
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
    if (!mounted || _loadingSong) return;
    setState(() {
      _loadingSong = true;
      _error = null;
    });
    final old = _mixer;
    try {
      final api = _settings.api;
      final song = await api.getSong(widget.songId);
      if (!mounted) return;
      final mixer = StemMixer(
        api: api,
        song: song,
        quality: _settings.quality,
        hqPitch: _settings.hqPitch,
      );
      setState(() {
        _mixer = mixer;
        _loadingSong = false;
      });
      old?.dispose();
      await mixer.init(startSemitones: old?.semitones ?? 0, startSpeed: old?.speed ?? 1.0);
      if (at != null && mounted && identical(_mixer, mixer) && mixer.error == null) {
        await mixer.seek(at);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loadingSong = false;
      });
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

  Widget _loadError(String message, {Duration? at}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => _load(at: at), child: const Text('Tentar novamente')),
            ],
          ),
        ),
      );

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
      return Scaffold(appBar: AppBar(), body: _loadError(_error!, at: mixer?.position));
    }
    if (_loadingSong || mixer == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: mixer,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Biblioteca'),
          actions: [
            IconButton(
              tooltip: 'Gravar por cima',
              icon: const Icon(Icons.mic_none),
              onPressed: _rec == _Rec.idle && !mixer.loading && mixer.error == null
                  ? () => _startRecordingFlow(mixer)
                  : null,
            ),
            PopupMenuButton<String>(
              enabled: !mixer.loading && mixer.error == null,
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
            ? _loadError(mixer.error!, at: mixer.position)
            : _shortcuts(mixer, _playerLayout(context, mixer)),
      ),
    );
  }

  Widget _playerLayout(BuildContext context, StemMixer mixer) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locked = _rec != _Rec.idle;

    Widget lock(Widget child) => IgnorePointer(
          ignoring: locked,
          child: AnimatedOpacity(
            opacity: locked ? 0.45 : 1,
            duration: const Duration(milliseconds: 150),
            child: child,
          ),
        );

    final playback = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ChordPanel(mixer: mixer),
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 10),
              lock(_transport(context, mixer)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        StudioPanel(child: lock(_controls(context, mixer))),
      ],
    );

    final tracks = StudioPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: colors.primary, size: 20),
              const SizedBox(width: 9),
              Text('Mixer', style: theme.textTheme.titleLarge),
              const Spacer(),
              Text(
                mixer.stems.length == 1 ? '1 faixa' : '${mixer.stems.length} faixas',
                style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (var index = 0; index < mixer.stems.length; index++) ...[
            if (index > 0) const Divider(),
            _stemRow(mixer, mixer.stems[index]),
          ],
        ],
      ),
    );

    return MaxWidth(
      width: 1240,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          return ListView(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 18, wide ? 28 : 16, 28),
            children: [
              Row(
                children: [
                  StudioIcon(icon: Icons.graphic_eq_rounded, color: colors.primary, size: wide ? 54 : 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      mixer.song.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: wide ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: playback),
                    const SizedBox(width: 18),
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          tracks,
                          const SizedBox(height: 14),
                          StudioPanel(
                            padding: EdgeInsets.zero,
                            child: ExpansionTile(
                              shape: const Border(),
                              collapsedShape: const Border(),
                              leading: const Icon(Icons.keyboard_outlined, size: 20),
                              title: const Text('Atalhos de teclado'),
                              expandedAlignment: Alignment.centerLeft,
                              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              children: [_shortcutHelp(context)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                playback,
                const SizedBox(height: 14),
                tracks,
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _stemRow(StemMixer mixer, String stem) {
    final take = mixer.song.takeById(stem);
    return _StemRow(
      mixer: mixer,
      stem: stem,
      label: take?.name ?? stemLabel(stem),
      onDelete: take == null || _rec != _Rec.idle ? null : () => _deleteTake(mixer, take),
    );
  }

  /// Atalhos de teclado (desktop): espaço toca/pausa, setas navegam e mudam o tom,
  /// L marca o loop, Esc limpa o loop, [ e ] mudam a velocidade.
  Widget _shortcuts(StemMixer m, Widget child) {
    if (_rec != _Rec.idle || m.loading) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => m.toggle(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => m.skip(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => m.skip(5),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => m.setSemitones(m.semitones + 1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => m.setSemitones(m.semitones - 1),
        const SingleActivator(LogicalKeyboardKey.keyL): m.markLoop,
        const SingleActivator(LogicalKeyboardKey.escape): m.clearLoop,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
            m.setSpeed((m.speed - 0.05).clamp(0.5, 1.5)),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
            m.setSpeed((m.speed + 0.05).clamp(0.5, 1.5)),
      },
      child: Focus(autofocus: true, child: child),
    );
  }

  Widget _shortcutHelp(BuildContext context) {
    final style =
        TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45));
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
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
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
                  if (w <= 0) return const SizedBox.shrink();
                  final a = (m.loopA!.inMilliseconds / total).clamp(0.0, 1.0) * w;
                  final b = (m.loopB!.inMilliseconds / total).clamp(0.0, 1.0) * w;
                  return Stack(children: [
                    Positioned(
                      left: pad + a,
                      width: b - a,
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
              semanticFormatterCallback: (value) => _fmt(Duration(milliseconds: value.round())),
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
              Text(_fmt(Duration(milliseconds: value.round())),
                  style: TextStyle(color: muted, fontSize: 12)),
              const Spacer(),
              Text(_fmt(m.duration), style: TextStyle(color: muted, fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              tooltip: 'Voltar 5 segundos',
              onPressed: m.loading ? null : () => m.skip(-5),
              icon: const Icon(Icons.replay_5_rounded),
            ),
            const SizedBox(width: 12),
            IconButton.filled(
              style: IconButton.styleFrom(fixedSize: const Size.square(58)),
              tooltip: m.playing ? 'Pausar' : 'Tocar',
              iconSize: 32,
              onPressed: m.loading ? null : m.toggle,
              icon: m.loading
                  ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(m.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            const SizedBox(width: 12),
            IconButton.outlined(
              tooltip: 'Avançar 5 segundos',
              onPressed: m.loading ? null : () => m.skip(5),
              icon: const Icon(Icons.forward_5_rounded),
            ),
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
                tooltip: 'Baixar um semitom',
                onPressed: m.loading || m.semitones <= -6 ? null : () => m.setSemitones(m.semitones - 1),
                icon: const Icon(Icons.remove),
              ),
              TextButton(
                  onPressed: m.loading || m.semitones == 0 ? null : () => m.setSemitones(0),
                  child: const Text('Zerar')),
              IconButton(
                tooltip: 'Subir um semitom',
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
            onChanged: m.loading ? null : (v) => m.setSpeed(v),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: m.loading ? null : m.markLoop,
              icon: const Icon(Icons.repeat, size: 18),
              label: Text(loopLabel),
            ),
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
    final analysis = mixer.song.analysis;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (analysis == null || analysis.chords.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 19),
        child: Text(
          'Sem acordes detectados',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      );
    }

    final flats = prefersFlats(transposeKey(analysis.key.name, mixer.semitones));
    String name(ChordSegment chord) => transposeChord(chord.chord, mixer.semitones, flats: flats);

    final seconds = mixer.position.inMilliseconds / 1000;
    var index = analysis.chordIndexAt(seconds);
    if (index < 0) index = seconds < analysis.chords.first.start ? 0 : analysis.chords.length - 1;
    final current = analysis.chords[index];
    final upcoming = analysis.chords.skip(index + 1).where((chord) => chord.chord != 'N').take(3);
    final caption = theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant);

    final currentChord = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Acorde atual', style: caption),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            current.chord == 'N' ? '—' : name(current),
            style: theme.textTheme.displaySmall?.copyWith(color: colors.primary),
          ),
        ),
      ],
    );
    if (upcoming.isEmpty) return currentChord;

    final nextChords = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Próximos acordes', style: caption),
        const SizedBox(height: 9),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final chord in upcoming)
              Container(
                constraints: const BoxConstraints(minWidth: 36),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(name(chord), textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
              ),
          ],
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [currentChord, const SizedBox(height: 14), nextChords],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: currentChord),
            const SizedBox(width: 16),
            Expanded(flex: 5, child: nextChords),
          ],
        );
      },
    );
  }
}

class _StemRow extends StatelessWidget {
  final StemMixer mixer;
  final String stem;
  final String label;
  final VoidCallback? onDelete;

  const _StemRow({
    required this.mixer,
    required this.stem,
    required this.label,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (color, icon) = switch (stem) {
      'vocals' => (const Color(0xFFF3A79B), Icons.mic_none_rounded),
      'drums' => (const Color(0xFFF2C57D), Icons.album_outlined),
      'bass' => (const Color(0xFFCAA9F2), Icons.graphic_eq_rounded),
      'guitar' => (const Color(0xFF8CDCCB), Icons.music_note_rounded),
      'piano' => (const Color(0xFF9FBFFF), Icons.piano_rounded),
      'other' => (const Color(0xFFBBC8A2), Icons.layers_outlined),
      _ => (
          colors.primary,
          mixer.song.isTake(stem) ? Icons.mic_none_rounded : Icons.multitrack_audio_rounded
        ),
    };
    final audible = mixer.effectiveVolume(stem) > 0;
    final gain = mixer.volumes[stem]!;
    final trackColor = audible ? color : colors.onSurfaceVariant;
    final ready = !mixer.loading;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: StudioIcon(color: trackColor, icon: icon, size: 36),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: audible ? colors.onSurface : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _StemToggle(
                      title: 'M',
                      hint: 'Silenciar $label',
                      active: mixer.muted.contains(stem),
                      color: color,
                      onPressed: ready ? () => mixer.toggleMute(stem) : null,
                    ),
                    const SizedBox(width: 5),
                    _StemToggle(
                      title: 'S',
                      hint: 'Solo de $label',
                      active: mixer.solo.contains(stem),
                      color: color,
                      onPressed: ready ? () => mixer.toggleSolo(stem) : null,
                    ),
                    if (onDelete != null)
                      IconButton(
                        tooltip: 'Excluir gravação',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: onDelete,
                      ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 27,
                        child: SliderTheme(
                          data: theme.sliderTheme.copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                          ),
                          child: Slider(
                            value: gain,
                            activeColor: trackColor,
                            semanticFormatterCallback: (value) =>
                                'Volume de $label, ${(value * 100).round()}%',
                            onChanged: ready ? (value) => mixer.setVolume(stem, value) : null,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '${(gain * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StemToggle extends StatelessWidget {
  final String title;
  final String hint;
  final bool active;
  final Color color;
  final VoidCallback? onPressed;

  const _StemToggle({
    required this.title,
    required this.hint,
    required this.active,
    required this.color,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: hint,
      child: Semantics(
        toggled: active,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(34, 32),
            foregroundColor: active ? color : colors.onSurfaceVariant,
            backgroundColor: active ? color.withValues(alpha: 0.17) : null,
            side: BorderSide(color: active ? color : colors.outlineVariant),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: onPressed,
          child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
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
