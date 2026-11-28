import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../shared/api.dart';
import '../../shared/widgets.dart';

int absenceLimit(JsonMap record) =>
    record['attendance_mode'] == 'day' ? 1 : record['units'] as int;

class AbsenceInput extends StatelessWidget {
  final String label, value;
  final int maximum;
  final bool enabled;
  final ValueChanged<String> onChanged;
  const AbsenceInput({
    super.key,
    required this.label,
    required this.value,
    required this.maximum,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final count = int.tryParse(value);
    final invalid = value.isNotEmpty && (count == null || count > maximum);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      child: TextFormField(
        initialValue: value,
        enabled: enabled,
        selectAllOnFocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: invalid ? scheme.error : scheme.onSurface),
        decoration: fieldDecoration(
          context,
          hint: '0–$maximum',
          enabled: enabled,
        ),
        onChanged: onChanged,
      ),
    );
  }
}

class RecordGrid extends StatefulWidget {
  final Api api;
  final JsonMap journal;
  final List<JsonMap> records;
  final bool grades;
  const RecordGrid({
    super.key,
    required this.api,
    required this.journal,
    required this.records,
    this.grades = false,
  });

  @override
  State<RecordGrid> createState() => _RecordGridState();
}

class _RecordGridState extends State<RecordGrid> {
  final changes = <String, Map<String, String>>{};
  final horizontal = ScrollController();
  late final records = [...widget.records]
    ..sort((a, b) {
      final dateOrder = (a[dateKey] as String).compareTo(b[dateKey]);
      if (dateOrder != 0) return dateOrder;
      return (a['created'] as String).compareTo(b['created']);
    });
  late final sessionNumbers = <String, int>{
    if (!widget.grades)
      for (final group in records.fold(<String, List<JsonMap>>{}, (days, row) {
        days.putIfAbsent(row['date'], () => []).add(row);
        return days;
      }).values)
        if (group.length > 1)
          for (final (index, row) in group.indexed) row['id']: index + 1,
  };
  late final rosterSize = {
    for (final record in records)
      for (final row in record[rowsKey] as List) row['enrollment'],
  }.length;
  String? period;
  String search = '';
  String? error;
  bool saving = false, draftOnly = false, confirmingClose = false;
  String get dateKey => widget.grades ? 'held_on' : 'date';
  String get rowsKey => widget.grades ? 'grades' : 'attendance';

  String columnTitle(JsonMap record) {
    if (widget.grades) return "${record['label']}\nMáx. ${record['max_score']}";
    final date = DateFormat('dd/MM').format(DateTime.parse(record['date']));
    final session = sessionNumbers[record['id']];
    final unit = record['attendance_mode'] == 'day'
        ? '1 dia'
        : "${record['units']} aula(s)";
    return '$date${session == null ? '' : ' · #$session'}\n$unit';
  }

  @override
  void dispose() {
    horizontal.dispose();
    super.dispose();
  }

  String original(JsonMap row) => widget.grades
      ? switch (row['status']) {
          'Lançada' => '${row['score']}'.replaceAll('.', ','),
          'Pendente' => '',
          _ => row['status'] as String,
        }
      : '${row['absences']}';

  void edit(JsonMap record, JsonMap row, String text) {
    final id = record['id'] as String, enrollment = row['enrollment'] as String;
    setState(() {
      if (text == original(row)) {
        changes[id]?.remove(enrollment);
        if (changes[id]?.isEmpty == true) changes.remove(id);
      } else {
        changes.putIfAbsent(id, () => {})[enrollment] = text;
      }
      error = null;
    });
  }

  JsonMap? parse(JsonMap record, String enrollment, String value) {
    if (widget.grades) {
      final score = double.tryParse(value.replaceAll(',', '.'));
      if (value.isNotEmpty &&
          (score == null ||
              !score.isFinite ||
              score < 0 ||
              score > record['max_score'])) {
        return null;
      }
      return {
        'enrollment': enrollment,
        'score': score,
        'status': value.isEmpty ? 'Pendente' : 'Lançada',
      };
    }
    final count = int.tryParse(value);
    if (count == null || count < 0 || count > absenceLimit(record)) return null;
    return {
      'enrollment': enrollment,
      'absences': count,
      'status': count == 0 ? 'Presente' : 'Ausente',
    };
  }

  Future<void> save() async {
    final payload = <JsonMap>[];
    for (final record in records) {
      final dirty = changes[record['id']];
      if (dirty == null) continue;
      final cells = <JsonMap>[];
      for (final value in dirty.entries) {
        final cell = parse(record, value.key, value.value);
        if (cell == null) {
          final row = (record[rowsKey] as List).firstWhere(
            (row) => row['enrollment'] == value.key,
          );
          setState(
            () => error = widget.grades
                ? "${row['student_name']} · ${record['label']}: informe uma nota de 0 a ${record['max_score']}."
                : "${row['student_name']} · ${DateFormat('dd/MM').format(DateTime.parse(record['date']))}: informe de 0 a ${absenceLimit(record)} faltas.",
          );
          return;
        }
        cells.add(cell);
      }
      payload.add({
        'id': record['id'],
        'revision': record['revision'],
        'cells': cells,
      });
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.send(
        'POST',
        "journals/${widget.journal['id']}/${widget.grades ? 'grades' : 'attendance'}",
        {(widget.grades ? 'assessments' : 'lessons'): payload},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget cell(BuildContext context, JsonMap record, JsonMap? row) {
    if (row == null) {
      return const Tooltip(
        message: 'Fora da lista desta data',
        child: Text('—'),
      );
    }
    final value = changes[record['id']]?[row['enrollment']] ?? original(row);
    final justified = row['status'] == 'Justificada';
    final editable =
        widget.journal['canEdit'] == true &&
        record['state'] == 'Rascunho' &&
        (widget.grades
            ? ['Pendente', 'Lançada'].contains(row['status'])
            : !justified);
    if (!editable) {
      return Tooltip(
        message: justified ? 'Falta justificada' : record['state'],
        child: Text(
          justified
              ? '$value · Just.'
              : value.isEmpty
              ? 'Pendente'
              : value,
        ),
      );
    }

    final key = ValueKey("${record['id']}:${row['enrollment']}");
    if (!widget.grades) {
      return AbsenceInput(
        key: key,
        label: "Faltas de ${row['student_name']} em ${record['date']}",
        value: value,
        maximum: absenceLimit(record),
        enabled: !saving,
        onChanged: (value) => edit(record, row, value),
      );
    }
    return TextFormField(
      key: key,
      initialValue: value,
      enabled: !saving,
      selectAllOnFocus: true,
      textInputAction: TextInputAction.next,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      decoration: fieldDecoration(context, hint: 'Nota', enabled: !saving),
      onChanged: (value) => edit(record, row, value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final periods = records
        .map((r) => (r[dateKey] as String).substring(0, 7))
        .toSet()
        .toList();
    final current = period ?? periods.lastOrNull;
    final columns = records
        .where(
          (r) =>
              (r[dateKey] as String).startsWith(current ?? '') &&
              (!draftOnly || r['state'] == 'Rascunho'),
        )
        .toList();
    final labels = <String, String>{};
    final entries = <String, Map<String, JsonMap>>{};
    for (final record in columns) {
      final key = record['id'] as String;
      entries[key] = {};
      for (final row in List<JsonMap>.from(record[rowsKey])) {
        final enrollment = row['enrollment'] as String;
        labels[enrollment] = row['student_name'] as String;
        entries[key]![enrollment] = row;
      }
    }
    final needle = search.trim().toLowerCase();
    final ids =
        labels.keys
            .where((id) => labels[id]!.toLowerCase().contains(needle))
            .toList()
          ..sort((a, b) => labels[a]!.compareTo(labels[b]!));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dirty = changes.values.fold(0, (total, rows) => total + rows.length);
    final canEditDrafts =
        widget.journal['canEdit'] == true &&
        records.any((record) => record['state'] == 'Rascunho');
    final textScale = MediaQuery.textScalerOf(context);
    final rowHeight = canEditDrafts
        ? fieldHeight(context) + textScale.scale(16)
        : textScale.scale(42);
    final cellWidth = widget.grades ? 122.0 : 98.0;

    return PopScope(
      canPop: dirty == 0 && !saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || saving || confirmingClose || dirty == 0) return;
        confirmingClose = true;
        final discard = await confirm(
          context,
          'Descartar as alterações da tabela?',
        );
        confirmingClose = false;
        if (discard && context.mounted) Navigator.pop(context);
      },
      child: SizedBox(
        width: (260 + records.length * cellWidth).clamp(560.0, 1080.0),
        height: (240 + rosterSize * rowHeight).clamp(460.0, 760.0),
        child: EditorPage(
          title: widget.grades ? 'Grade de notas' : 'Frequência mensal',
          body: LayoutBuilder(
            builder: (context, viewport) {
              final grid = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        widget.journal['subject'],
                        style: theme.textTheme.titleMedium,
                      ),
                      if (periods.length > 1)
                        SizedBox(
                          width: 136,
                          child: selector('Mês', current, [
                            for (final p in periods)
                              DropdownMenuItem(
                                value: p,
                                child: Text(
                                  '${p.substring(5)}/${p.substring(0, 4)}',
                                ),
                              ),
                          ], (value) => setState(() => period = value)),
                        ),
                      if (records.isNotEmpty)
                        SizedBox(
                          width: 200,
                          child: TextField(
                            decoration: fieldDecoration(
                              context,
                              hint: 'Buscar aluno',
                            ),
                            onChanged: (value) =>
                                setState(() => search = value),
                          ),
                        ),
                      if (canEditDrafts)
                        FilterChip(
                          label: const Text('Somente rascunhos'),
                          selected: draftOnly,
                          onSelected: (value) =>
                              setState(() => draftOnly = value),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!widget.grades && columns.isNotEmpty)
                    Text(
                      '0 indica presença. Cada coluna informa se o registro conta dias ou aulas.',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (error != null)
                    Text(error!, style: TextStyle(color: scheme.error)),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ids.isEmpty
                        ? Center(
                            child: Text(
                              needle.isNotEmpty ? 'Nenhum aluno encontrado.' : 'Nenhum registro neste mês com os filtros aplicados.',
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, box) {
                              final nameWidth = box.maxWidth < 460
                                  ? 126.0
                                  : 210.0;
                              final naturalWidth =
                                  nameWidth + columns.length * cellWidth;
                              final width = naturalWidth < box.maxWidth
                                  ? box.maxWidth
                                  : naturalWidth;
                              final columnWidth =
                                  (width - nameWidth) / columns.length;
                              Widget row({
                                required Widget title,
                                required List<Widget> cells,
                                required bool header,
                                int index = 0,
                              }) {
                                final background = header
                                    ? scheme.surfaceContainerHigh
                                    : index.isEven
                                    ? scheme.surfaceContainerLowest
                                    : scheme.surfaceContainerLow;
                                return ColoredBox(
                                  color: background,
                                  child: SizedBox(
                                    height: rowHeight,
                                    child: Stack(
                                      children: [
                                        Row(
                                          children: [
                                            SizedBox(width: nameWidth),
                                            for (final cell in cells)
                                              SizedBox(
                                                width: columnWidth,
                                                child: Center(
                                                  child: ConstrainedBox(
                                                    constraints: BoxConstraints(
                                                      maxWidth: cellWidth - 12,
                                                    ),
                                                    child: cell,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        AnimatedBuilder(
                                          animation: horizontal,
                                          child: SizedBox(
                                            width: nameWidth,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              child: title,
                                            ),
                                          ),
                                          builder: (_, child) => Positioned(
                                            left: horizontal.hasClients
                                                ? horizontal.offset
                                                : 0,
                                            top: 0,
                                            bottom: 0,
                                            child: ColoredBox(
                                              color: background,
                                              child: Center(child: child),
                                            ),
                                          ),
                                        ),
                                        const Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: PixelDivider(),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              return Scrollbar(
                                controller: horizontal,
                                thumbVisibility: naturalWidth > box.maxWidth,
                                notificationPredicate: (notification) =>
                                    notification.metrics.axis ==
                                    Axis.horizontal,
                                child: SingleChildScrollView(
                                  controller: horizontal,
                                  scrollDirection: Axis.horizontal,
                                  child: SizedBox(
                                    width: width,
                                    height: box.maxHeight,
                                    child: Column(
                                      children: [
                                        row(
                                          header: true,
                                          title: const Text('Aluno'),
                                          cells: [
                                            for (final record in columns)
                                              Tooltip(
                                                message: widget.grades
                                                    ? "${record['label']} · ${record['state']}"
                                                    : "${record['content']} · ${record['state']}",
                                                child: Text(
                                                  columnTitle(record),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      theme.textTheme.bodySmall,
                                                ),
                                              ),
                                          ],
                                        ),
                                        Expanded(
                                          child: ListView.builder(
                                            itemCount: ids.length,
                                            itemBuilder: (context, index) {
                                              final id = ids[index];
                                              return row(
                                                header: false,
                                                index: index,
                                                title: Tooltip(
                                                  message: labels[id]!,
                                                  child: Text(
                                                    labels[id]!,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                ),
                                                cells: [
                                                  for (final record in columns)
                                                    cell(
                                                      context,
                                                      record,
                                                      entries[record['id']]?[id],
                                                    ),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
              final minHeight = textScale.scale(196) + 2 * rowHeight;
              return viewport.maxHeight >= minHeight
                  ? grid
                  : SingleChildScrollView(
                      child: SizedBox(height: minHeight, child: grid),
                    );
            },
          ),
          actions: [
            if (dirty > 0)
              Text(
                '$dirty alteração(ões) pendente(s)',
                style: theme.textTheme.bodySmall,
              ),
            if (canEditDrafts)
              button(
                'Salvar alterações',
                saving || dirty == 0 ? null : save,
                loading: saving,
                primary: true,
              ),
          ],
        ),
      ),
    );
  }
}
