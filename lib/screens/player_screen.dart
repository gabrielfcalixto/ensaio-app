import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../audio/stem_mixer.dart';
import '../models.dart';
import '../music/chords.dart';
import '../widgets/responsive.dart';

class PlayerScreen extends StatefulWidget {
  final ApiClient api;
  final String songId;
  const PlayerScreen({super.key, required this.api, required this.songId});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  StemMixer? _mixer;
  String? _error;
  double? _dragging;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final song = await widget.api.getSong(widget.songId);
      final mixer = StemMixer(api: widget.api, song: song);
      setState(() => _mixer = mixer);
      await mixer.init();
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _mixer?.dispose();
    super.dispose();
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
                for (final s in mixer.stems) PopupMenuItem(value: s, child: Text(stemLabel(s))),
                const PopupMenuDivider(),
                const PopupMenuItem(value: '_reset', child: Text('Restaurar mix')),
              ],
            ),
          ],
        ),
        body: mixer.error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(mixer.error!)))
            : _shortcuts(
                mixer,
                LayoutBuilder(builder: (context, c) {
                  final main = [
                    _ChordPanel(mixer: mixer),
                    const SizedBox(height: 20),
                    _transport(context, mixer),
                    const SizedBox(height: 12),
                    _controls(context, mixer),
                  ];
                  final stems = [for (final s in mixer.stems) _StemRow(mixer: mixer, stem: s)];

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
  const _StemRow({required this.mixer, required this.stem});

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
            width: 76,
            child: Text(
              stemLabel(stem),
              style: TextStyle(color: audible ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.35)),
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
