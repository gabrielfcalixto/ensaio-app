import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Endereço do backend. No emulador Android, 10.0.2.2 aponta para o seu PC.
/// Pode ser trocado em tempo de build: --dart-define=API_URL=http://192.168.0.10:8000
String get _defaultUrl {
  const configured = String.fromEnvironment('API_URL');
  if (configured.isNotEmpty) return configured;
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8000'
      : 'http://localhost:8000';
}

class AppSettings extends ChangeNotifier {
  String baseUrl = _defaultUrl;
  String apiKey = '';

  /// 'hifi' = FLAC 24 bits sem perda; 'standard' = AAC 256 kbps (economiza dados)
  String quality = 'hifi';

  /// Tom em alta qualidade: o servidor transpõe com Signalsmith em vez do player
  /// mudar em tempo real. Soa melhor, mas cada mudança de tom recarrega as faixas.
  bool hqPitch = false;

  /// Atraso de ida e volta do aparelho (saída + entrada), descontado das gravações.
  int latencyMs = 0;

  /// Dispositivo de entrada (interface de áudio, microfone USB...). Vazio = padrão do sistema.
  String inputDeviceId = '';
  String inputDeviceLabel = '';

  /// 1 = mono (voz, guitarra direto na interface), 2 = estéreo
  int recordChannels = 1;

  ApiClient get api => ApiClient(baseUrl: baseUrl, apiKey: apiKey);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('baseUrl') ?? _defaultUrl;
    apiKey = p.getString('apiKey') ?? '';
    quality = p.getString('quality') ?? 'hifi';
    hqPitch = p.getBool('hqPitch') ?? false;
    latencyMs = p.getInt('latencyMs') ?? 0;
    inputDeviceId = p.getString('inputDeviceId') ?? '';
    inputDeviceLabel = p.getString('inputDeviceLabel') ?? '';
    recordChannels = p.getInt('recordChannels') ?? 1;
  }

  Future<void> save({
    String? baseUrl,
    String? apiKey,
    String? quality,
    bool? hqPitch,
    int? latencyMs,
    String? inputDeviceId,
    String? inputDeviceLabel,
    int? recordChannels,
  }) async {
    final p = await SharedPreferences.getInstance();
    if (baseUrl != null) await p.setString('baseUrl', this.baseUrl = baseUrl.trim());
    if (apiKey != null) await p.setString('apiKey', this.apiKey = apiKey.trim());
    if (quality != null) await p.setString('quality', this.quality = quality);
    if (hqPitch != null) await p.setBool('hqPitch', this.hqPitch = hqPitch);
    if (latencyMs != null) await p.setInt('latencyMs', this.latencyMs = latencyMs.clamp(0, 1000));
    if (inputDeviceId != null) await p.setString('inputDeviceId', this.inputDeviceId = inputDeviceId);
    if (inputDeviceLabel != null) await p.setString('inputDeviceLabel', this.inputDeviceLabel = inputDeviceLabel);
    if (recordChannels != null) await p.setInt('recordChannels', this.recordChannels = recordChannels);
    notifyListeners();
  }
}
