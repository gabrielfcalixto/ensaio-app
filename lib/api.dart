import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class ApiClient {
  final String baseUrl;
  final String apiKey;

  ApiClient({required String baseUrl, this.apiKey = ''})
      : baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  Map<String, String> get headers => apiKey.isEmpty ? {} : {'X-API-Key': apiKey};

  Uri _u(String path, [Map<String, String>? query]) => Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Never _fail(http.Response r) {
    String msg = 'Erro ${r.statusCode}';
    try {
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      if (body is Map && body['detail'] != null) msg = body['detail'].toString();
    } catch (_) {}
    throw ApiException(msg);
  }

  dynamic _json(http.Response r) {
    if (r.statusCode >= 400) _fail(r);
    if (r.body.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  Future<bool> health() async {
    final r = await http.get(_u('/health'), headers: headers).timeout(const Duration(seconds: 5));
    return r.statusCode == 200;
  }

  Future<List<Song>> listSongs() async {
    final r = await http.get(_u('/songs'), headers: headers);
    return (_json(r) as List).map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Song> getSong(String id) async {
    final r = await http.get(_u('/songs/$id'), headers: headers);
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  /// Envia uma música. Com [separate] falso, vira uma faixa só (ex.: uma ideia gravada no app).
  Future<Song> upload(String filePath, {String? title, bool separate = true}) async {
    final req = http.MultipartRequest('POST', _u('/songs'))
      ..headers.addAll(headers)
      ..files.add(await http.MultipartFile.fromPath('file', filePath))
      ..fields['separate'] = separate ? 'true' : 'false';
    if (title != null && title.trim().isNotEmpty) req.fields['title'] = title.trim();
    final streamed = await req.send();
    final r = await http.Response.fromStream(streamed);
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  Future<void> delete(String id) async {
    final r = await http.delete(_u('/songs/$id'), headers: headers);
    if (r.statusCode >= 400) _fail(r);
  }

  Future<Song> retry(String id) async {
    final r = await http.post(_u('/songs/$id/retry'), headers: headers);
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  /// Envia uma gravação feita por cima da música. [offset] é a posição da música (s)
  /// em que a gravação começou; [latencyMs] é descontado do início do arquivo.
  Future<Song> uploadTake(
    String songId,
    String filePath, {
    required String name,
    String? instrument,
    required double offset,
    required int latencyMs,
    int semitones = 0,
    double speed = 1.0,
  }) async {
    final req = http.MultipartRequest('POST', _u('/songs/$songId/takes'))
      ..headers.addAll(headers)
      ..files.add(await http.MultipartFile.fromPath('file', filePath))
      ..fields['name'] = name
      ..fields['offset'] = offset.toStringAsFixed(3)
      ..fields['latency_ms'] = '${latencyMs.clamp(0, 1000)}'
      ..fields['semitones'] = '$semitones'
      ..fields['speed'] = speed.toStringAsFixed(3);
    if (instrument != null) req.fields['instrument'] = instrument;
    final r = await http.Response.fromStream(await req.send());
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  Future<void> deleteTake(String songId, String takeId) async {
    final r = await http.delete(_u('/songs/$songId/takes/$takeId'), headers: headers);
    if (r.statusCode >= 400) _fail(r);
  }

  /// [quality]: 'hifi' (FLAC 24 bits, sem perda) ou 'standard' (AAC 256 kbps).
  Uri stemUri(String id, String stem, {int semitones = 0, String quality = 'hifi'}) => _u(
        '/songs/$id/stems/$stem',
        {'quality': quality, if (semitones != 0) 'semitones': '$semitones'},
      );
}
