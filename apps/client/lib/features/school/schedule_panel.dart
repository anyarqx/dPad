import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

import '../../shared/api.dart';
import '../../shared/search_picker.dart';
import '../../shared/date_input.dart';
import '../../shared/widgets.dart';

const weekDays = [
  'Segunda',
  'Terça',
  'Quarta',
  'Quinta',
  'Sexta',
  'Sábado',
  'Domingo',
];
String clockTime(dynamic minutes) =>
    '${'${(minutes as int) ~/ 60}'.padLeft(2, '0')}:${'${minutes % 60}'.padLeft(2, '0')}';

int parseMinutes(String value) {
  final match = RegExp(r'^(\d{1,2}):?(\d{2})$').firstMatch(value.trim());
  if (match == null) {
    throw const FormatException('Informe o horário, como 07:30 ou 0730.');
  }
  final hour = int.parse(match[1]!), rest = int.parse(match[2]!);
  if (hour > 24 || rest > 59 || (hour == 24 && rest != 0)) {
    throw const FormatException('Informe um horário válido.');
  }
  return hour * 60 + rest;
}

class SchedulePanel extends StatefulWidget {
  final Api api;
  final JsonMap group;
  final List<JsonMap> otherClasses;
  final bool configure;
  final VoidCallback? openEditor;
  const SchedulePanel({
    super.key,
    required this.api,
    required this.group,
    required this.configure,
    this.openEditor,
    this.otherClasses = const [],
  });
  @override
  State<SchedulePanel> createState() => _SchedulePanelState();
}

class _SchedulePanelState extends State<SchedulePanel> {
  late Future<dynamic> pending;
  late DateTime at = DateTime.now().year == widget.group['school_year']
      ? DateTime.now()
      : DateTime(widget.group['school_year'], 1, 1);
  bool all = false, dateChosen = false;
  final weekScroll = ScrollController();
  @override
  void dispose() {
    weekScroll.dispose();
    super.dispose();
  }

  Future<void> editModels(JsonMap? model) async {
    final models = List<JsonMap>.from(await widget.api.get('period-models'));
    if (!mounted) return;
    final year = widget.group['school_year'] as int;
    final id = await pickChoice(
      context,
      title: 'Modelo de períodos',
      choices: [
        for (final m in models)
          if (m['archived'] == 0 &&
              DateTime.parse(m['valid_from']).year <= year &&
              DateTime.parse(m['valid_to']).year >= year)
            SearchChoice(
              m['id'],
              m['name'],
              description: "${m['valid_from']} a ${m['valid_to']}",
            ),
        SearchChoice('new', 'Criar modelo de períodos'),
      ],
      selected: model?['id'],
    );
    if (!mounted || id == null) return;
    if (id == 'new') {
      final saved = await openEditor<JsonMap>(
        context,
        PeriodModelEditor(api: widget.api, year: widget.group['school_year']),
      );
      if (saved == null || !mounted) return;
      await assignModel(saved['id']);
    } else {
      await assignModel(id);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    pending = widget.api.get(
      'classes/${widget.group['id']}/schedule?grid=true',
    );
  }

  void refresh() {
    if (mounted) setState(load);
  }

  JsonMap slotValidity(JsonMap? source) {
    final year = widget.group['school_year'];
    final first = '$year-01-01', last = '$year-12-31';
    final from = source?['valid_from'] as String?;
    final to = source?['valid_to'] as String?;
    if (from == null ||
        to == null ||
        from.compareTo(last) > 0 ||
        to.compareTo(first) < 0) {
      return {'valid_from': first, 'valid_to': last};
    }
    return {
      'valid_from': from.compareTo(first) < 0 ? first : from,
      'valid_to': to.compareTo(last) > 0 ? last : to,
    };
  }

  @override
  void didUpdateWidget(covariant SchedulePanel old) {
    super.didUpdateWidget(old);
    if (old.group['id'] != widget.group['id']) {
      at = DateTime(widget.group['school_year'], 1, 1);
      dateChosen = false;
      all = false;
      load();
    }
  }

  Future<void> edit(
    JsonMap? model,
    String reference, {
    JsonMap? old,
    JsonMap? preset,
  }) async {
    try {
      final result = await Future.wait([
        widget.api.get('classes/${widget.group['id']}/journals'),
        widget.api.get('teachers'),
      ]);
      final journals = List<JsonMap>.from(result[0])
          .where(
            (journal) =>
                old != null ||
                (journal['phase'] as String).toLowerCase() ==
                    (widget.group['grade'] as String).toLowerCase(),
          )
          .toList();
      if (!mounted) return;
      if (journals.isEmpty) {
        feedback(
          context,
          'Adicione componentes à fase da turma em Org. Acadêmica.',
        );
        return;
      }
      final saved = await showEditorDialog<(String, String)>(
        context: context,
        builder: (_) => _SlotForm(
          api: widget.api,
          group: widget.group,
          otherClasses: widget.otherClasses,
          journals: journals,
          teachers: List<JsonMap>.from(result[1]),
          slot: old,
          preset: preset ?? slotValidity(model),
        ),
      );
      if (saved != null && mounted) {
        setState(() {
          final (from, to) = saved;
          if (from.isNotEmpty &&
              (from.compareTo(reference) > 0 || to.compareTo(reference) < 0)) {
            at = DateTime.parse(from);
            dateChosen = true;
          }
          load();
        });
      }
    } catch (e) {
      if (mounted) feedbackError(context, e);
    }
  }

  Future<void> shareSchedule(List<JsonMap> rows) async {
    try {
      final targets = widget.otherClasses;
      if (targets.isEmpty) {
        feedback(
          context,
          'Nenhuma outra turma da mesma fase neste ano letivo.',
        );
        return;
      }
      final ids = await pickMany(
        context,
        title: 'Aplicar a turmas da mesma fase',
        choices: [
          for (final g in targets)
            SearchChoice(g['id'], g['name'], description: g['period_label']),
        ],
        maximum: 30,
      );
      if (ids == null || ids.isEmpty || !mounted) return;
      await widget.api.send('POST', 'schedule/apply', {
        'classes': ids.toList(),
        'slots': [
          for (final r in rows)
            {
              'component': r['component'],
              'weekday': r['weekday'],
              'start_minute': r['start_minute'],
              'end_minute': r['end_minute'],
              'valid_from': r['valid_from'],
              'valid_to': r['valid_to'],
            },
        ],
      });
      if (mounted) {
        feedback(
          context,
          'Horários aplicados em ${ids.length} turma(s). Defina os docentes e as salas da oferta.',
        );
      }
    } catch (e) {
      if (mounted) feedbackError(context, e);
    }
  }

  Future<void> assignModel(String id) async {
    await widget.api.send('POST', 'schedule/apply', {
      'classes': [widget.group['id']],
      'period_model': id,
      'slots': [],
    });
    if (!mounted) return;
    setState(() {
      dateChosen = false;
      load();
    });
  }

  Future<void> referenceDate(String reference) async {
    final date = TextEditingController(text: reference);
    final value = await showEditorDialog<DateTime>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Data de referência'),
        content: field('Data', date, kind: FieldKind.isoDate),
        actions: [
          TextButton(
            onPressed: () {
              final value = schoolDate(date.text);
              if (value != null && value.year == widget.group['school_year']) {
                Navigator.pop(c, value);
              }
            },
            child: const Text('Consultar'),
          ),
        ],
      ),
    );
    date.dispose();
    if (value == null || !mounted) return;
    setState(() {
      at = value;
      dateChosen = true;
      all = false;
    });
  }

  Widget grid(List<JsonMap> rows, String iso, JsonMap? activeModel) {
    final current =
        activeModel != null &&
        (all ||
            (activeModel['valid_from'].compareTo(iso) <= 0 &&
                activeModel['valid_to'].compareTo(iso) >= 0));
    final periods = <(int, int), String>{
      for (final p in List<JsonMap>.from(current ? activeModel['periods'] : []))
        (p['start_minute'], p['end_minute']): p['label'],
    };
    final cells = <(int, int, int), List<JsonMap>>{};
    for (final row in rows) {
      final start = row['start_minute'] as int, end = row['end_minute'] as int;
      periods.putIfAbsent((start, end), () => '');
      cells.putIfAbsent((row['weekday'], start, end), () => []).add(row);
    }
    final intervals = periods.keys.toList()
      ..sort(
        (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
      );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = BorderSide(color: theme.dividerColor);
    const columns = {0: FixedColumnWidth(96)};
    Widget header(String label, Color color, {bool period = false}) =>
        ColoredBox(
          color: color,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              label,
              style: period
                  ? theme.textTheme.bodySmall
                  : theme.textTheme.labelLarge,
            ),
          ),
        );

    Widget slot(JsonMap entry) => InkWell(
      onTap: widget.configure ? () => edit(activeModel, iso, old: entry) : null,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry['subject'], style: theme.textTheme.titleSmall),
            Text(
              [
                if (entry['teacher_name'] != 'Não atribuído')
                  entry['teacher_name'],
                if (entry['room'] != '') entry['room'],
                if (all)
                  "${date(entry['valid_from'])} a ${date(entry['valid_to'])}",
              ].join('\n'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );

    Widget cell(int day, (int, int) interval) {
      final entries = cells[(day, interval.$1, interval.$2)] ?? [];
      return Material(
        color: day >= 6
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainerLowest,
        child: entries.isNotEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: entries.map(slot).toList(),
              )
            : SizedBox(
                height: 46,
                child: widget.configure
                    ? Tooltip(
                        message:
                            'Adicionar em ${weekDays[day - 1]} às ${clockTime(interval.$1)}',
                        child: InkWell(
                          onTap: () => edit(
                            activeModel,
                            iso,
                            preset: {
                              'weekday': day,
                              'start_minute': interval.$1,
                              'end_minute': interval.$2,
                              ...slotValidity(current ? activeModel : null),
                            },
                          ),
                          child: Icon(
                            FLucideIcons.plus,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : null,
              ),
      );
    }

    return LayoutBuilder(
      builder: (c, size) {
        final width = size.maxWidth.clamp(920.0, double.infinity);
        final canScroll = width > size.maxWidth;
        final table = Scrollbar(
          controller: weekScroll,
          thumbVisibility: canScroll,
          notificationPredicate: (event) =>
              event.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: weekScroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.only(bottom: canScroll ? 10 : 0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: width,
                maxWidth: width,
                maxHeight: (size.maxHeight - (canScroll ? 10 : 0)).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Table(
                    columnWidths: columns,
                    border: TableBorder.all(color: line.color),
                    children: [
                      TableRow(
                        children: [
                          header('Período', scheme.surfaceContainerHigh),
                          for (final (index, label) in weekDays.indexed)
                            header(
                              label,
                              index >= 5
                                  ? scheme.surfaceContainer
                                  : scheme.surfaceContainerHigh,
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (intervals.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        widget.configure
                            ? 'Adicione um horário nesta vigência.'
                            : 'Nenhum horário nesta vigência.',
                      ),
                    ),
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      child: Table(
                        columnWidths: columns,
                        border: TableBorder(
                          left: line,
                          right: line,
                          bottom: line,
                          horizontalInside: line,
                          verticalInside: line,
                        ),
                        defaultVerticalAlignment:
                            TableCellVerticalAlignment.intrinsicHeight,
                        children: [
                          for (final interval in intervals)
                            TableRow(
                              children: [
                                header(
                                  [
                                    if (periods[interval]!.isNotEmpty)
                                      periods[interval],
                                    "${clockTime(interval.$1)}–${clockTime(interval.$2)}",
                                  ].join('\n'),
                                  scheme.surfaceContainerLow,
                                  period: true,
                                ),
                                for (var day = 1; day <= weekDays.length; day++)
                                  cell(day, interval),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return Align(alignment: Alignment.topLeft, child: table);
      },
    );
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<dynamic>(
    future: pending,
    builder: (c, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${snapshot.error}'),
              button('Tentar novamente', refresh),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final iso = at.toIso8601String().substring(0, 10);
      bool applies(JsonMap row, String on) =>
          row['valid_from'].compareTo(on) <= 0 &&
          row['valid_to'].compareTo(on) >= 0;
      final model = snapshot.data['model'] as JsonMap?;
      final allRows = List<JsonMap>.from(snapshot.data['slots']);
      final dates = allRows.map((r) => r['valid_from'] as String).toList()
        ..sort();
      final reference = !dateChosen && !allRows.any((r) => applies(r, iso))
          ? (dates.lastOrNull ??
                    (model != null && !applies(model, iso)
                        ? model['valid_from']
                        : iso))
                as String
          : iso;
      final rows = all
          ? allRows
          : allRows.where((r) => applies(r, reference)).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.openEditor != null)
                button(
                  'Editar na Org. Acadêmica',
                  widget.openEditor,
                  icon: FLucideIcons.pencil,
                ),
              if (widget.configure)
                button(
                  'Adicionar horário',
                  () => edit(model, reference),
                  icon: FLucideIcons.plus,
                  primary: true,
                ),
              button(
                DateFormat('dd/MM/yyyy').format(DateTime.parse(reference)),
                () => referenceDate(reference),
                icon: FLucideIcons.calendarDays,
              ),
              if (widget.configure)
                button(model?['name'] ?? 'Modelo de períodos', () async {
                  try {
                    await editModels(model);
                  } catch (e) {
                    if (c.mounted) feedbackError(c, e);
                  }
                }),
              FilterChip(
                label: const Text('Todas as vigências'),
                selected: all,
                onSelected: (value) => setState(() => all = value),
              ),
              if (widget.configure &&
                  rows.isNotEmpty &&
                  rows.every((r) => r['component'] != null))
                TextButton(
                  onPressed: () => shareSchedule(rows),
                  child: const Text('Aplicar a outras turmas'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(child: grid(rows, reference, model)),
        ],
      );
    },
  );
}

class _SlotForm extends StatefulWidget {
  final Api api;
  final JsonMap group;
  final List<JsonMap> otherClasses;
  final List<JsonMap> journals, teachers;
  final JsonMap? slot, preset;
  const _SlotForm({
    required this.api,
    required this.group,
    required this.otherClasses,
    required this.journals,
    required this.teachers,
    this.slot,
    this.preset,
  });
  @override
  State<_SlotForm> createState() => _SlotFormState();
}

class _SlotFormState extends State<_SlotForm> {
  late String? journal = widget.slot?['journal'];
  Set<String> teachers = {}, additionalClasses = {};
  JsonMap? get selectedJournal =>
      widget.journals.where((j) => j['id'] == journal).firstOrNull;

  List<JsonMap> get assignments =>
      List<JsonMap>.from(selectedJournal?['teachers'] ?? [])
          .where(
            (t) =>
                t['valid_from'].compareTo(to.text) <= 0 &&
                t['valid_to'].compareTo(from.text) >= 0,
          )
          .toList();

  Future<void> pickTeachers() async {
    final subject = selectedJournal?['subject_id'];
    final sorted = [...widget.teachers]
      ..sort((a, b) {
        final aLinked = (a['subjects'] as List).contains(subject);
        final bLinked = (b['subjects'] as List).contains(subject);
        if (aLinked == bLinked) {
          return (a['name'] as String).compareTo(b['name']);
        }
        return aLinked ? -1 : 1;
      });
    final picked = await pickMany(
      context,
      title: 'Docentes para esta vigência',
      choices: [
        for (final t in sorted)
          SearchChoice(
            t['id'],
            t['name'],
            description: (t['subjects'] as List).contains(subject)
                ? 'Vinculado à disciplina'
                : '',
          ),
      ],
      selected: teachers,
      maximum: 12,
    );
    if (mounted && picked != null) {
      teachers = picked;
      checkAvailability();
    }
  }

  JsonMap get initial => widget.slot ?? widget.preset ?? {};
  late String weekday = '${initial['weekday'] ?? 1}';
  late final start = TextEditingController(
        text: initial['start_minute'] == null
            ? ''
            : clockTime(initial['start_minute']),
      ),
      end = TextEditingController(
        text: initial['end_minute'] == null
            ? ''
            : clockTime(initial['end_minute']),
      ),
      from = TextEditingController(text: initial['valid_from'] ?? ''),
      to = TextEditingController(text: initial['valid_to'] ?? ''),
      room = TextEditingController(text: widget.slot?['room'] ?? '');
  bool saving = false;
  String? error, conflict;
  Timer? validation;
  int validationToken = 0;
  List<TextEditingController> get inputs => [start, end, from, to, room];

  JsonMap fields() => {
    'journal': journal,
    'weekday': int.parse(weekday),
    'start_minute': parseMinutes(start.text),
    'end_minute': parseMinutes(end.text),
    'valid_from': from.text.trim(),
    'valid_to': to.text.trim(),
    'room': room.text,
    if (assignments.isEmpty && teachers.isNotEmpty)
      'teacher_ids': teachers.toList(),
    if (widget.slot != null) 'revision': widget.slot!['revision'],
  };

  @override
  void initState() {
    super.initState();
    for (final input in inputs) {
      input.addListener(checkAvailability);
    }
  }

  void checkAvailability() {
    validation?.cancel();
    final token = ++validationToken;
    setState(() => conflict = null);
    if (saving ||
        journal == null ||
        schoolDate(from.text) == null ||
        schoolDate(to.text) == null) {
      return;
    }
    final JsonMap body;
    try {
      body = fields();
    } on FormatException {
      return;
    }
    validation = Timer(const Duration(milliseconds: 240), () async {
      try {
        await widget.api.send('POST', 'schedule/check', {
          ...body,
          if (widget.slot != null) 'id': widget.slot!['id'],
        });
      } on ApiException catch (e) {
        if (!mounted || token != validationToken || saving) return;
        if (e.status == 409 && e.message.startsWith('Conflito de horário')) {
          setState(() => conflict = e.message);
        }
      }
    });
  }

  @override
  void dispose() {
    validation?.cancel();
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    final fromDate = schoolDate(from.text);
    final toDate = schoolDate(to.text);
    if (fromDate == null || toDate == null || toDate.isBefore(fromDate)) {
      setState(() => error = 'Informe as datas de vigência em ordem.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final values = fields();
      if (additionalClasses.isEmpty) {
        await widget.api.send(
          widget.slot == null ? 'POST' : 'PATCH',
          widget.slot == null ? 'schedule' : 'schedule/${widget.slot!['id']}',
          values,
        );
      } else {
        await widget.api.send('POST', 'schedule/apply', {
          'classes': [widget.group['id'], ...additionalClasses],
          'source_class': widget.group['id'],
          'slots': [
            {...values, 'component': selectedJournal!['component']},
          ],
        });
      }
      if (mounted) Navigator.pop(context, (from.text.trim(), to.text.trim()));
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is ApiException &&
              e.status == 409 &&
              e.message.startsWith('Conflito de horário')) {
            conflict = e.message;
          } else {
            error = e.toString().replaceFirst('Exception: ', '');
          }
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) => AlertDialog(
    title: Row(
      children: [
        Expanded(
          child: Text(
            widget.slot == null ? 'Adicionar horário' : 'Editar horário',
          ),
        ),
        if (conflict != null)
          Tooltip(
            message: conflict!,
            child: Icon(
              FLucideIcons.circleAlert,
              color: Theme.of(c).colorScheme.error,
            ),
          ),
      ],
    ),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            selector(
              'Diário / componente',
              journal,
              [
                for (final j in widget.journals)
                  DropdownMenuItem(
                    value: j['id'] as String,
                    child: Text(
                      '${j['subject']} · ${j['phase'] ?? ''} · ${j['teacher_name']}',
                    ),
                  ),
              ],
              (v) {
                journal = v;
                teachers.clear();
                checkAvailability();
              },
            ),
            if (journal != null)
              if (assignments.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: saving || widget.teachers.isEmpty
                        ? null
                        : pickTeachers,
                    icon: const Icon(FLucideIcons.users, size: 16),
                    label: Text(
                      teachers.isEmpty
                          ? 'Selecionar docentes'
                          : widget.teachers
                                .where((t) => teachers.contains(t['id']))
                                .map((t) => t['name'])
                                .join(', '),
                    ),
                  ),
                )
              else
                readOnlyValue(
                  'Docentes na vigência',
                  Text(assignments.map((t) => t['name']).toSet().join(', ')),
                ),
            if (widget.preset?['start_minute'] != null && widget.slot == null)
              readOnlyValue(
                'Dia e período',
                Text(
                  '${weekDays[int.parse(weekday) - 1]} · ${start.text}–${end.text}',
                ),
              )
            else ...[
              selector(
                'Dia da semana',
                weekday,
                [
                  for (var i = 1; i <= 7; i++)
                    DropdownMenuItem(value: '$i', child: Text(weekDays[i - 1])),
                ],
                (v) {
                  weekday = v!;
                  checkAvailability();
                },
              ),
              FormColumns(
                minWidth: 180,
                children: [
                  field('Início', start, kind: FieldKind.time, hint: 'HH:MM'),
                  field('Término', end, kind: FieldKind.time, hint: 'HH:MM'),
                ],
              ),
            ],
            FormColumns(
              minWidth: 180,
              children: [
                field(
                  'Vigência inicial',
                  from,
                  kind: FieldKind.isoDate,
                  tip: 'Primeira data em que este horário se aplica.',
                ),
                field(
                  'Vigência final',
                  to,
                  kind: FieldKind.isoDate,
                  tip: 'Último dia em que este horário se aplica.',
                ),
              ],
            ),
            field(
              'Sala / ambiente',
              room,
              tip: 'Use um identificador consistente. Sala vazia não participa da verificação de conflito.',
            ),
            if (widget.slot == null && widget.otherClasses.isNotEmpty)
              button(
                additionalClasses.isEmpty
                    ? 'Incluir outras turmas'
                    : '${additionalClasses.length} turma(s) adicional(is)',
                saving
                    ? null
                    : () async {
                        final chosen = await pickMany(
                          c,
                          title: 'Outras turmas da mesma fase',
                          choices: [
                            for (final group in widget.otherClasses)
                              SearchChoice(
                                group['id'],
                                group['name'],
                                description:
                                    '${group['period_label']} · ${group['shift']}',
                              ),
                          ],
                          selected: additionalClasses,
                          maximum: 29,
                        );
                        if (mounted && chosen != null) {
                          setState(() => additionalClasses = chosen);
                        }
                      },
                icon: FLucideIcons.layers,
              ),
            if (additionalClasses.isNotEmpty)
              const Text(
                'Sala e docentes informados serão aplicados somente à turma principal.',
              ),
            if (conflict != null)
              ColoredBox(
                color: Theme.of(c).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    conflict!,
                    style: TextStyle(
                      color: Theme.of(c).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.slot != null)
        TextButton(
          onPressed: saving
              ? null
              : () async {
                  if (!await confirm(c, 'Excluir este horário?') ||
                      !c.mounted) {
                    return;
                  }
                  try {
                    await widget.api.send(
                      'POST',
                      'schedule/${widget.slot!['id']}/delete',
                      {'revision': widget.slot!['revision']},
                    );
                    if (c.mounted) Navigator.pop(c, ('', ''));
                  } catch (e) {
                    if (mounted) setState(() => error = '$e');
                  }
                },
          child: const Text('Excluir'),
        ),
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(c),
        child: const Text('Cancelar'),
      ),
      button(
        'Salvar horário',
        saving || journal == null || conflict != null ? null : save,
        primary: true,
        loading: saving,
      ),
    ],
  );
}

class PeriodModelEditor extends StatefulWidget {
  final Api api;
  final int year;
  const PeriodModelEditor({super.key, required this.api, required this.year});
  @override
  State<PeriodModelEditor> createState() => _PeriodModelEditorState();
}

class _PeriodModelEditorState extends State<PeriodModelEditor> {
  final name = TextEditingController();
  late final from = TextEditingController(text: '${widget.year}-01-01'),
      to = TextEditingController(text: '${widget.year}-12-31');
  final periods = <(TextEditingController, TextEditingController)>[
    (TextEditingController(), TextEditingController()),
  ];
  final removed = <(TextEditingController, TextEditingController)>[];
  String? error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [name, from, to]) {
      c.dispose();
    }
    for (final (start, end) in [...periods, ...removed]) {
      start.dispose();
      end.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.send('POST', 'period-models', {
        'name': name.text,
        'valid_from': from.text,
        'valid_to': to.text,
        'periods': [
          for (final (index, (start, end)) in periods.indexed)
            {
              'start_minute': parseMinutes(start.text),
              'end_minute': parseMinutes(end.text),
              'label': '${index + 1}ª aula',
            },
        ],
      });
      if (mounted) Navigator.pop(context, JsonMap.from(result));
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : '$e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => EditorPage(
    title: 'Modelo de períodos',
    body: ListView(
      children: [
        field('Nome do modelo', name, hint: 'Ex.: Matutino'),
        FormColumns(
          children: [
            field('Vigência inicial', from, kind: FieldKind.isoDate),
            field('Vigência final', to, kind: FieldKind.isoDate),
          ],
        ),
        for (final (index, (start, end)) in periods.indexed)
          Row(
            children: [
              SizedBox(width: 50, child: Text('${index + 1}ª aula')),
              Expanded(
                child: FormColumns(
                  minWidth: 95,
                  children: [
                    field('Início', start, hint: 'HH:MM', kind: FieldKind.time),
                    field('Término', end, hint: 'HH:MM', kind: FieldKind.time),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remover período',
                onPressed: busy || periods.length == 1
                    ? null
                    : () =>
                          setState(() => removed.add(periods.removeAt(index))),
                icon: const Icon(FLucideIcons.x, size: 16),
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: busy || periods.length >= 16
                ? null
                : () => setState(
                    () => periods.add((
                      TextEditingController(text: periods.last.$2.text),
                      TextEditingController(),
                    )),
                  ),
            icon: const Icon(FLucideIcons.plus, size: 16),
            label: const Text('Adicionar período'),
          ),
        ),
        if (error != null)
          Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
      ],
    ),
    actions: [
      button('Salvar modelo', busy ? null : save, loading: busy, primary: true),
    ],
  );
}
