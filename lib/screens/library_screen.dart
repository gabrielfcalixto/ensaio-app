import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../settings.dart';
import '../widgets/responsive.dart';
import '../widgets/studio.dart';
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
  int _refreshId = 0;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettingsChanged);
    _refresh();
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _poll?.cancel();
    super.dispose();
  }

  void _onSettingsChanged() {
    _songs = [];
    _refresh(showLoading: true);
  }

  Future<void> _refresh({bool showLoading = false}) async {
    if (!mounted) return;
    final refreshId = ++_refreshId;
    _poll?.cancel();
    if (showLoading) setState(() => _loading = true);
    try {
      final songs = await widget.settings.api.listSongs();
      if (!mounted || refreshId != _refreshId) return;
      setState(() {
        _songs = songs;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || refreshId != _refreshId) return;
      setState(() {
        _error = 'Não foi possível falar com o servidor.\n$e';
        _loading = false;
      });
    }
    if (_songs.any((s) => s.isBusy)) {
      _poll = Timer(const Duration(seconds: 3), _refresh);
    }
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.audio);
      final path = picked?.files.single.path;
      if (!mounted || path == null) return;
      await widget.settings.api.upload(path);
      await _refresh();
    } catch (e) {
      _snack('Falha no envio: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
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

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SettingsScreen(settings: widget.settings)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: MaxWidth(
          width: 1152,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                StudioIcon(color: colors.primary, icon: Icons.graphic_eq_rounded, size: 34, filled: true),
                const SizedBox(width: 10),
                Text('Ensaio', style: theme.textTheme.titleLarge),
                const Spacer(),
                IconButton.outlined(
                  tooltip: 'Ajustes',
                  onPressed: _openSettings,
                  icon: const Icon(Icons.tune_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
      ),
      body: MaxWidth(
        width: 1152,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 740;
            return RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: _LibraryHero(
                            uploading: _uploading,
                            onUpload: _upload,
                            onRecord: _recordIdea,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
                            child: Row(
                              children: [
                                Text('Músicas', style: theme.textTheme.titleLarge),
                                if (!_loading && _error == null && _songs.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Semantics(
                                    label: '${_songs.length} músicas',
                                    excludeSemantics: true,
                                    child: Text(
                                      '${_songs.length}',
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(color: colors.onSurfaceVariant),
                                    ),
                                  ),
                                ],
                                const Spacer(),
                                IconButton(
                                  onPressed: _loading ? null : () => _refresh(showLoading: true),
                                  tooltip: 'Atualizar biblioteca',
                                  icon: const Icon(Icons.refresh_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_loading)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(48),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          )
                        else if (_error != null)
                          SliverToBoxAdapter(
                            child: _LibraryMessage(
                              icon: Icons.cloud_off_outlined,
                              title: 'Falha na conexão',
                              detail: _error!,
                              action: OutlinedButton(
                                onPressed: () => _refresh(showLoading: true),
                                child: const Text('Tentar novamente'),
                              ),
                            ),
                          )
                        else if (_songs.isEmpty)
                          const SliverToBoxAdapter(
                            child: _LibraryMessage(
                              icon: Icons.library_music_outlined,
                              title: 'Nenhuma música ainda.',
                              detail: 'Adicione um áudio para separar as faixas.',
                            ),
                          )
                        else ...[
                          if (wide) const SliverToBoxAdapter(child: _SongTableHeader()),
                          SliverList.builder(
                            itemCount: _songs.length,
                            itemBuilder: (context, index) {
                              final song = _songs[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _SongRow(
                                  song: song,
                                  wide: wide,
                                  onOpen: () => _open(song),
                                  onDelete: () => _confirmDelete(song),
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LibraryHero extends StatelessWidget {
  final bool uploading;
  final VoidCallback onUpload;
  final VoidCallback onRecord;

  const _LibraryHero({
    required this.uploading,
    required this.onUpload,
    required this.onRecord,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 500;
        return ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  'assets/estudio.jpg',
                  fit: BoxFit.cover,
                  alignment: compact ? Alignment.centerRight : Alignment.center,
                  excludeFromSemantics: true,
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: compact
                          ? const [Color(0xF0101814), Color(0xB5101814), Color(0x45101814)]
                          : const [Color(0xF0101814), Color(0x98101814), Color(0x14101814)],
                      stops: const [0, 0.53, 1],
                    ),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: compact ? 188 : 220),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 34, vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Biblioteca',
                          style: theme.textTheme.displaySmall?.copyWith(
                            color: const Color(0xFFF1F5F2),
                            fontSize: compact ? 34 : 46,
                          ),
                        ),
                        const SizedBox(height: 19),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: uploading ? null : onUpload,
                              icon: uploading
                                  ? const SizedBox.square(
                                      dimension: 17,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.add_rounded, size: 20),
                              label: Text(uploading ? 'Enviando' : 'Adicionar música'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFF1F5F2),
                                backgroundColor: const Color(0x99101814),
                                side: const BorderSide(color: Color(0xFF74877A)),
                              ),
                              onPressed: uploading ? null : onRecord,
                              icon: const Icon(Icons.mic_none_rounded, size: 19),
                              label: const Text('Gravar ideia'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LibraryMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final Widget? action;

  const _LibraryMessage({
    required this.icon,
    required this.title,
    required this.detail,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StudioPanel(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 38),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StudioIcon(icon: icon, color: theme.colorScheme.primary, size: 48),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(detail,
                textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class _SongTableHeader extends StatelessWidget {
  const _SongTableHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 12, 11),
      child: DefaultTextStyle.merge(
        style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        child: const Row(
          children: [
            Expanded(child: Text('Título')),
            SizedBox(width: 74, child: Text('Tom')),
            SizedBox(width: 66, child: Text('BPM')),
            SizedBox(width: 76, child: Text('Duração')),
            SizedBox(width: 116, child: Text('Status')),
            SizedBox(width: 66),
          ],
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  final Song song;
  final bool wide;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _SongRow({
    required this.song,
    required this.wide,
    required this.onOpen,
    required this.onDelete,
  });

  String get _duration {
    final seconds = song.duration;
    if (seconds == null) return '—';
    final minutes = seconds ~/ 60;
    return '$minutes:${(seconds % 60).floor().toString().padLeft(2, '0')}';
  }

  String get _status {
    if (song.isDone) return 'Pronto';
    if (song.hasError) return 'Erro';
    return song.status == 'queued' ? 'Na fila' : 'Processando';
  }

  String get _detail {
    if (song.hasError) return 'Toque para tentar novamente';
    if (song.isBusy) return song.stage ?? _status;
    return [
      if (!song.separate) 'Gravação',
      if (!wide && song.keyName != null) 'Tom ${song.keyName}',
      if (!wide && song.bpm != null) '${song.bpm!.round()} BPM',
      if (!wide && song.duration != null) _duration,
    ].join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = song.hasError
        ? colors.error
        : song.isBusy
            ? colors.secondary
            : colors.primary;
    final metadata = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final canOpen = song.isDone || song.hasError;

    return StudioPanel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: canOpen ? onOpen : null,
        onLongPress: song.isBusy ? null : onDelete,
        onSecondaryTap: song.isBusy ? null : onDelete,
        child: Padding(
          padding: EdgeInsets.fromLTRB(wide ? 16 : 12, 12, wide ? 12 : 8, 12),
          child: Row(
            children: [
              StudioIcon(
                color: song.separate ? colors.primary : colors.secondary,
                icon: song.separate ? Icons.music_note_rounded : Icons.mic_none_rounded,
                size: 40,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title,
                        maxLines: wide ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium),
                    if (_detail.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(_detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: metadata),
                    ],
                  ],
                ),
              ),
              if (wide) ...[
                SizedBox(width: 74, child: Text(song.keyName ?? '—', style: metadata)),
                SizedBox(width: 66, child: Text(song.bpm?.round().toString() ?? '—', style: metadata)),
                SizedBox(width: 76, child: Text(_duration, style: metadata)),
                SizedBox(
                  width: 116,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child:
                            Text(_status, style: theme.textTheme.labelMedium?.copyWith(color: statusColor)),
                      ),
                    ),
                  ),
                ),
              ],
              if (song.isBusy)
                const SizedBox(
                    width: 32,
                    child: Center(
                        child: SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )))
              else
                SizedBox(
                  width: 32,
                  child: Icon(song.hasError ? Icons.replay_rounded : Icons.play_arrow_rounded,
                      size: 23, color: statusColor),
                ),
              if (song.isBusy && wide) const SizedBox(width: 34),
              if (!song.isBusy)
                SizedBox(
                  width: 34,
                  child: PopupMenuButton<String>(
                    tooltip: 'Opções de ${song.title}',
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.more_horiz_rounded, color: colors.onSurfaceVariant, size: 21),
                    itemBuilder: (_) =>
                        const [PopupMenuItem(value: 'delete', child: Text('Excluir música'))],
                    onSelected: (_) => onDelete(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
