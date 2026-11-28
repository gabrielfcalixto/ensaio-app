import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../settings.dart';

/// Grava voz ou instrumento em WAV 44,1 kHz 16 bits (sem perda).
///
/// Para instrumentos, ganho automático, cancelamento de eco e supressão de ruído
/// ficam desligados: eles achatam a dinâmica e cortam harmônicos.
class TakeRecorder {
  final AppSettings settings;
  final AudioRecorder _rec = AudioRecorder();
  final Stopwatch _clock = Stopwatch();
  String? _path;

  TakeRecorder(this.settings);

  Duration get elapsed => _clock.elapsed;

  static Future<List<InputDevice>> inputDevices() async {
    final r = AudioRecorder();
    try {
      return await r.listInputDevices();
    } catch (_) {
      return const [];
    } finally {
      await r.dispose();
    }
  }

  Future<bool> ensurePermission() async {
    try {
      return await _rec.hasPermission();
    } catch (_) {
      // Windows e Linux não pedem permissão
      return true;
    }
  }

  /// Nível de entrada em dBFS (-160 a 0), para o medidor.
  Stream<double> levels() =>
      _rec.onAmplitudeChanged(const Duration(milliseconds: 80)).map((a) => a.current);

  Future<void> start() async {
    final dir = await getTemporaryDirectory();
    _path = '${dir.path}${Platform.pathSeparator}ensaio_take_${DateTime.now().millisecondsSinceEpoch}.wav';
    final device = settings.inputDeviceId.isEmpty
        ? null
        : InputDevice(id: settings.inputDeviceId, label: settings.inputDeviceLabel);
    await _rec.start(
      RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 44100,
        numChannels: settings.recordChannels,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        device: device,
      ),
      path: _path!,
    );
    _clock
      ..reset()
      ..start();
  }

  /// Para a gravação e devolve o arquivo.
  Future<File?> stop() async {
    _clock.stop();
    final path = await _rec.stop() ?? _path;
    if (path == null) return null;
    final f = File(path);
    return await f.exists() ? f : null;
  }

  Future<void> cancel() async {
    _clock.stop();
    await _rec.cancel();
  }

  Future<void> dispose() => _rec.dispose();
}
