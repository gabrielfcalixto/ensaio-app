import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../settings.dart';
import '../widgets/responsive.dart';
import 'idea_recorder_screen.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class LibraryScreen extends StatefulWidget {
  final AppSettings settings;
  const LibraryScreen({super.key, required this.settings});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<Song> _songs = [];
  String? _error;
  bool _loading = true;
  bool _uploading = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    widget.settings.removeListener(_refresh);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final songs = await widget.settings.api.listSongs();
      if (!mounted) return;
      setState(() {
        _songs = songs;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível falar com o servidor.\n$e';
        _loading = false;
      });
    }
    _schedulePoll();
  }

  /// Enquanto houver música processando, atualiza a cada 3 s.
  void _schedulePoll() {
    _poll?.cancel();
    if (_songs.any((s) => s.isBusy)) {
      _poll = Timer(const Duration(seconds: 3), _refresh);
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.audio);
    final path = picked?.files.single.path;
    if (path == null) return;
    setState(() => _uploading = true);
    try {
      await widget.settings.api.upload(path);
      await _refresh();
    } catch (e) {
      _snack('Falha no envio: $e');
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _recordIdea() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => IdeaRecorderScreen(settings: widget.settings)),
    );
    if (saved == true) await _refresh();
  }

    Future<void> _confirmDelete(Song s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Excluir música'),
        content: Text('"${s.title}" e as faixas separadas serão apagadas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.settings.api.delete(s.id);
      await _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _open(Song s) async {
    if (s.hasError) {
      try {
        await widget.settings.api.retry(s.id);
        await _refresh();
      } catch (e) {
        _snack('$e');
      }
      return;
    }
    if (!s.isDone) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PlayerScreen(settings: widget.settings, songId: s.id)),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _subtitle(Song s) {
    if (s.isBusy) return s.stage ?? 'Processando';
    if (s.hasError) return 'Erro. Toque para tentar de novo.';
    final parts = <String>[
      if (!s.separate) 'Gravação',
      if (s.keyName != null) 'Tom ${s.keyName}',
      if (s.bpm != null) '${s.bpm!.round()} BPM',
      if (s.duration != null) _fmt(s.duration!),
    ];
    return parts.join('  ·  ');
  }

  static String _fmt(double secs) {
    final m = secs ~/ 60;
    final s = (secs % 60).floor().toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ensaio', style: TextStyle(fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: 'Servidor',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SettingsScreen(settings: widget.settings)),
            ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.small(
            heroTag: 'ideia',
            tooltip: 'Gravar ideia',
            onPressed: _uploading ? null : _recordIdea,
            child: const Icon(Icons.mic_none),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'musica',
            onPressed: _uploading ? null : _upload,
            icon: _uploading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add),
            label: Text(_uploading ? 'Enviando' : 'Música'),
          ),
        ],
      ),
      body: MaxWidth(
       child: RefreshIndicator(
        onRefresh: _refresh,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: muted)),
                    ),
                  ])
                : _songs.isEmpty
                    ? ListView(children: [
                        Padding(
                          padding: const EdgeInsets.all(48),
                          child: Text(
                            'Nenhuma música ainda.\nEnvie um áudio para separar as faixas.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted),
                          ),
                        ),
                      ])
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: _songs.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 20, endIndent: 20),
                        itemBuilder: (_, i) {
                          final s = _songs[i];
                          // Clique direito no desktop, toque longo no celular: excluir
                          return GestureDetector(
                            onSecondaryTap: s.isBusy ? null : () => _confirmDelete(s),
                            child: ListTile(
                            title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(_subtitle(s), style: TextStyle(color: muted)),
                            trailing: s.isBusy
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : s.hasError
                                    ? const Icon(Icons.refresh, size: 20)
                                    : const Icon(Icons.chevron_right, size: 20),
                            onTap: () => _open(s),
                            onLongPress: s.isBusy ? null : () => _confirmDelete(s),
                            ),
                          );
                        },
                      ),
      ),
      ),
    );
  }
}
