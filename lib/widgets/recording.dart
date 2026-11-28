import 'package:flutter/material.dart';

/// Instrumentos sugeridos para nomear as gravações.
const instruments = {
  'vocals': 'Voz',
  'backing': 'Backing vocal',
  'guitar': 'Guitarra',
  'acoustic': 'Violão',
  'bass': 'Baixo',
  'keys': 'Teclado',
  'drums': 'Bateria',
  'other': 'Outro',
};

class RecordOptions {
  final String name;
  final String instrument;
  final bool countIn;
  RecordOptions({required this.name, required this.instrument, required this.countIn});
}

/// Folha de configuração antes de gravar.
class RecordSetupSheet extends StatefulWidget {
  final int takeNumber;
  final String inputLabel;
  final bool changedTempoOrKey;
  const RecordSetupSheet({
    super.key,
    required this.takeNumber,
    required this.inputLabel,
    required this.changedTempoOrKey,
  });

  @override
  State<RecordSetupSheet> createState() => _RecordSetupSheetState();
}

class _RecordSetupSheetState extends State<RecordSetupSheet> {
  String _instrument = 'vocals';
  bool _countIn = true;
  late final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Nova gravação', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in instruments.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _instrument == e.key,
                  onSelected: (_) => setState(() => _instrument = e.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Nome (opcional)',
              hintText: '${instruments[_instrument]} ${widget.takeNumber}',
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Contagem antes de começar'),
            subtitle: Text('Um compasso no andamento da música', style: TextStyle(color: muted)),
            value: _countIn,
            onChanged: (v) => setState(() => _countIn = v),
          ),
          Text('Entrada: ${widget.inputLabel}', style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            'Use fone de ouvido para a música não vazar na gravação.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          if (widget.changedTempoOrKey) ...[
            const SizedBox(height: 4),
            Text(
              'Tom ou velocidade alterados: a gravação será convertida para o original da música.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(Icons.fiber_manual_record, size: 18),
            label: const Text('Gravar'),
            onPressed: () => Navigator.pop(
              context,
              RecordOptions(
                name: _name.text.trim().isEmpty
                    ? '${instruments[_instrument]} ${widget.takeNumber}'
                    : _name.text.trim(),
                instrument: _instrument,
                countIn: _countIn,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Medidor de nível de entrada (dBFS). Verde até -12, amarelo até -3, vermelho acima.
class LevelMeter extends StatelessWidget {
  final double dbfs;
  const LevelMeter({super.key, required this.dbfs});

  @override
  Widget build(BuildContext context) {
    final v = ((dbfs + 60) / 60).clamp(0.0, 1.0);
    final color = dbfs > -3
        ? const Color(0xFFE5484D)
        : dbfs > -12
            ? const Color(0xFFF5C542)
            : const Color(0xFF46A758);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: LinearProgressIndicator(
          value: v,
          color: color,
          backgroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
        ),
      ),
    );
  }
}

/// Barra exibida durante a contagem e a gravação.
class RecordingBar extends StatelessWidget {
  final int? countIn;
  final Duration elapsed;
  final double level;
  final bool uploading;
  final VoidCallback onStop;
  final VoidCallback onCancel;

  const RecordingBar({
    super.key,
    required this.countIn,
    required this.elapsed,
    required this.level,
    required this.uploading,
    required this.onStop,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = elapsed.inMinutes;
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
          child: Row(
            children: [
              if (uploading) ...[
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 12),
                const Expanded(child: Text('Salvando a gravação')),
              ] else if (countIn != null) ...[
                Text('$countIn', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
                const SizedBox(width: 12),
                const Expanded(child: Text('Prepare-se')),
                TextButton(onPressed: onCancel, child: const Text('Cancelar')),
              ] else ...[
                const Icon(Icons.fiber_manual_record, color: Color(0xFFE5484D), size: 16),
                const SizedBox(width: 8),
                Text('$m:$s', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                const SizedBox(width: 16),
                Expanded(child: LevelMeter(dbfs: level)),
                const SizedBox(width: 8),
                TextButton(onPressed: onCancel, child: const Text('Descartar')),
                FilledButton(onPressed: onStop, child: const Text('Parar')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
