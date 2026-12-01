import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../api.dart';
import '../models.dart';

/// Toca todas as faixas de uma música em sincronia, com volume, mute e solo
/// por faixa, velocidade, tom e loop A-B.
///
/// Cada faixa é um AudioPlayer. O primeiro é o "mestre": a posição dele manda,
/// e um timer corrige a deriva dos outros periodicamente.
class StemMixer extends ChangeNotifier {
  static const _trackTimeout = Duration(seconds: 30);

  final ApiClient api;
  final Song song;

  /// 'hifi' (FLAC) ou 'standard' (AAC)
  final String quality;

  /// Se verdadeiro, o tom é sempre transposto no servidor (Signalsmith), com mais qualidade.
  final bool hqPitch;

  final Map<String, AudioPlayer> _players = {};
  final Map<String, double> volumes = {};
  final Set<String> muted = {};
  final Set<String> solo = {};
  final List<StreamSubscription> _subs = [];
  Timer? _syncTimer;

  bool loading = true;
  String? error;
  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  double speed = 1.0;
  int semitones = 0;
  Duration? loopA;
  Duration? loopB;
  bool _seeking = false;
  bool _disposed = false;

  /// Durante uma gravação o loop fica suspenso, senão a gravação desalinharia.
  bool recording = false;

  /// Android (ExoPlayer) e desktop (media_kit) fazem pitch em tempo real.
  /// No iOS o servidor devolve as faixas já transpostas.
  static bool get realtimePitch =>
      !kIsWeb && (Platform.isAndroid || Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  StemMixer({required this.api, required this.song, this.quality = 'hifi', this.hqPitch = false});

  bool get _pitchInPlayer => realtimePitch && !hqPitch;

  List<String> get stems => song.stems;
  AudioPlayer get _master => _players[stems.first]!;
  bool get loopActive => loopA != null && loopB != null && loopB! > loopA!;

  /// [startSemitones] e [startSpeed] permitem recriar o mixer (ex.: depois de uma gravação)
  /// mantendo o tom e a velocidade em que o músico estava.
  Future<void> init({int startSemitones = 0, double startSpeed = 1.0}) async {
    semitones = startSemitones.clamp(-6, 6);
    speed = startSpeed;
    try {
      for (final s in stems) {
        _players[s] = AudioPlayer();
        volumes[s] = 1.0;
      }
      await _loadSources(serverSemitones: _pitchInPlayer ? 0 : semitones);
      if (_disposed) return;
      if (_pitchInPlayer && semitones != 0) {
        final ratio = math.pow(2, semitones / 12).toDouble();
        await Future.wait(_players.values.map((p) => p.setPitch(ratio))).timeout(_trackTimeout);
        if (_disposed) return;
      }
      _subs.add(_master.positionStream.listen(_onPosition));
      _subs.add(_master.playerStateStream.listen((st) {
        if (st.processingState == ProcessingState.completed && !recording) {
          pause().then((_) => seek(loopActive ? loopA! : Duration.zero));
        }
      }));
      _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) => _resync());
    } on TimeoutException {
      error = 'As faixas demoraram para carregar.';
    } catch (e) {
      error = 'Não foi possível carregar as faixas: $e';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> _loadSources({required int serverSemitones}) async {
    final durations = await Future.wait(stems.map((s) {
      final uri = api.stemUri(song.id, s, semitones: serverSemitones, quality: quality);
      return _players[s]!.setAudioSource(AudioSource.uri(uri, headers: api.headers), preload: true);
    }), eagerError: true).timeout(_trackTimeout);
    if (_disposed) return;
    duration = durations.whereType<Duration>().fold(Duration.zero, (a, b) => b > a ? b : a);
    await Future.wait(_players.values.map((p) => p.setSpeed(speed))).timeout(_trackTimeout);
    if (!_disposed) _applyVolumes();
  }

  void _onPosition(Duration p) {
    if (_seeking) return;
    position = p;
    if (playing && !recording && loopActive && p >= loopB!) {
      seek(loopA!);
    }
    _notify();
  }

  Future<void> _resync() async {
    if (!playing || _seeking) return;
    final ref = _master.position;
    for (final entry in _players.entries) {
      if (entry.key == stems.first) continue;
      final diff = (entry.value.position - ref).inMilliseconds.abs();
      if (diff > 60) {
        await entry.value.seek(ref + const Duration(milliseconds: 20));
      }
    }
  }

  void play() {
    if (loading || error != null) return;
    playing = true;
    // play() só completa quando a reprodução para, então não esperamos
    for (final p in _players.values) {
      p.play();
    }
    _notify();
  }

  Future<void> pause() async {
    playing = false;
    await Future.wait(_players.values.map((p) => p.pause()));
    _notify();
  }

  Future<void> toggle() async {
    if (playing) {
      await pause();
    } else {
      play();
    }
  }

  Future<void> seek(Duration to) async {
    final clamped = Duration(milliseconds: to.inMilliseconds.clamp(0, math.max(0, duration.inMilliseconds - 50)));
    final wasPlaying = playing;
    _seeking = true;
    if (wasPlaying) await Future.wait(_players.values.map((p) => p.pause()));
    await Future.wait(_players.values.map((p) => p.seek(clamped)));
    position = clamped;
    _seeking = false;
    if (wasPlaying) {
      for (final p in _players.values) {
        p.play();
      }
    }
    _notify();
  }

  Future<void> skip(int seconds) => seek(position + Duration(seconds: seconds));

  // ---- Mix ----

  double effectiveVolume(String stem) {
    if (solo.isNotEmpty) return solo.contains(stem) ? volumes[stem]! : 0;
    return muted.contains(stem) ? 0 : volumes[stem]!;
  }

  void _applyVolumes() {
    for (final s in stems) {
      _players[s]!.setVolume(effectiveVolume(s));
    }
  }

  void setVolume(String stem, double v) {
    volumes[stem] = v;
    _applyVolumes();
    _notify();
  }

  void toggleMute(String stem) {
    if (!muted.remove(stem)) muted.add(stem);
    _applyVolumes();
    _notify();
  }

  void toggleSolo(String stem) {
    if (!solo.remove(stem)) solo.add(stem);
    _applyVolumes();
    _notify();
  }

  /// Modo ensaio: silencia só o instrumento de quem está tocando junto.
  void practiceWithout(String stem) {
    solo.clear();
    muted
      ..clear()
      ..add(stem);
    _applyVolumes();
    _notify();
  }

  void resetMix() {
    solo.clear();
    muted.clear();
    for (final s in stems) {
      volumes[s] = 1.0;
    }
    _applyVolumes();
    _notify();
  }

  // ---- Velocidade e tom ----

  Future<void> setSpeed(double s) async {
    speed = double.parse(s.toStringAsFixed(2));
    await Future.wait(_players.values.map((p) => p.setSpeed(speed)));
    _notify();
  }

  Future<void> setSemitones(int st) async {
    st = st.clamp(-6, 6);
    if (loading || error != null || st == semitones) return;
    semitones = st;
    if (_pitchInPlayer) {
      _notify();
      final ratio = math.pow(2, st / 12).toDouble();
      await Future.wait(_players.values.map((p) => p.setPitch(ratio)));
      return;
    }
    // Recarrega as faixas transpostas pelo servidor mantendo a posição
    final wasPlaying = playing;
    final at = position;
    loading = true;
    _notify();
    try {
      await pause().timeout(_trackTimeout);
      if (_disposed) return;
      await _loadSources(serverSemitones: st);
      if (_disposed) return;
      await seek(at).timeout(_trackTimeout);
    } on TimeoutException {
      error = 'As faixas demoraram para carregar após a mudança de tom.';
    } catch (e) {
      error = 'Falha ao mudar o tom: $e';
    } finally {
      loading = false;
      _notify();
    }
    if (wasPlaying && !_disposed) play();
  }

  // ---- Loop A-B ----

  void markLoop() {
    if (loopA == null || loopB != null) {
      loopA = position;
      loopB = null;
    } else if (position > loopA!) {
      loopB = position;
    } else {
      loopB = loopA;
      loopA = position;
    }
    _notify();
  }

  void clearLoop() {
    loopA = null;
    loopB = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    for (final p in _players.values) {
      p.dispose();
    }
    super.dispose();
  }
}
