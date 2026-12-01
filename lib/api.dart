import 'dart:async';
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
  static const _requestTimeout = Duration(seconds: 10);
  static const _uploadTimeout = Duration(minutes: 5);

  final String baseUrl;
  final String apiKey;

  ApiClient({required String baseUrl, this.apiKey = ''})
      : baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  Map<String, String> get headers => apiKey.isEmpty ? {} : {'X-API-Key': apiKey};

  Uri _u(String path, [Map<String, String>? query]) => Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<http.Response> _send(
    http.BaseRequest request, {
    Duration timeout = _requestTimeout,
  }) async {
    final client = http.Client();
    request.headers.addAll(headers);
    try {
      return await client.send(request).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw ApiException('O servidor não respondeu a tempo.');
    } finally {
      client.close();
    }
  }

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
    final r = await _send(http.Request('GET', _u('/health')), timeout: const Duration(seconds: 5));
    return r.statusCode == 200;
  }

  Future<List<Song>> listSongs() async {
    final r = await _send(http.Request('GET', _u('/songs')));
    return (_json(r) as List).map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Song> getSong(String id) async {
    final r = await _send(http.Request('GET', _u('/songs/$id')));
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  /// Envia uma música. Com [separate] falso, vira uma faixa só (ex.: uma ideia gravada no app).
  Future<Song> upload(String filePath, {String? title, bool separate = true}) async {
    final req = http.MultipartRequest('POST', _u('/songs'))
      ..files.add(await http.MultipartFile.fromPath('file', filePath))
      ..fields['separate'] = separate ? 'true' : 'false';
    if (title != null && title.trim().isNotEmpty) req.fields['title'] = title.trim();
    final r = await _send(req, timeout: _uploadTimeout);
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  Future<void> delete(String id) async {
    final r = await _send(http.Request('DELETE', _u('/songs/$id')));
    if (r.statusCode >= 400) _fail(r);
  }

  Future<Song> retry(String id) async {
    final r = await _send(http.Request('POST', _u('/songs/$id/retry')));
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
      ..files.add(await http.MultipartFile.fromPath('file', filePath))
      ..fields['name'] = name
      ..fields['offset'] = offset.toStringAsFixed(3)
      ..fields['latency_ms'] = '${latencyMs.clamp(0, 1000)}'
      ..fields['semitones'] = '$semitones'
      ..fields['speed'] = speed.toStringAsFixed(3);
    if (instrument != null) req.fields['instrument'] = instrument;
    final r = await _send(req, timeout: _uploadTimeout);
    return Song.fromJson(_json(r) as Map<String, dynamic>);
  }

  Future<void> deleteTake(String songId, String takeId) async {
    final r = await _send(http.Request('DELETE', _u('/songs/$songId/takes/$takeId')));
    if (r.statusCode >= 400) _fail(r);
  }

  /// [quality]: 'hifi' (FLAC 24 bits, sem perda) ou 'standard' (AAC 256 kbps).
  Uri stemUri(String id, String stem, {int semitones = 0, String quality = 'hifi'}) => _u(
        '/songs/$id/stems/$stem',
        {'quality': quality, if (semitones != 0) 'semitones': '$semitones'},
      );
}
