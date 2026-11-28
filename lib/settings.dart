import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Endereço do backend. No emulador Android, 10.0.2.2 aponta para o seu PC.
/// Pode ser trocado em tempo de build: --dart-define=API_URL=http://192.168.0.10:8000
const _defaultUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8000');

class AppSettings extends ChangeNotifier {
  String baseUrl = _defaultUrl;
  String apiKey = '';

  ApiClient get api => ApiClient(baseUrl: baseUrl, apiKey: apiKey);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('baseUrl') ?? _defaultUrl;
    apiKey = p.getString('apiKey') ?? '';
  }

  Future<void> save({required String baseUrl, required String apiKey}) async {
    this.baseUrl = baseUrl.trim();
    this.apiKey = apiKey.trim();
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', this.baseUrl);
    await p.setString('apiKey', this.apiKey);
    notifyListeners();
  }
}
