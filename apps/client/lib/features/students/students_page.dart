import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

import '../../shared/api.dart';
import '../../shared/record_selection.dart';
import '../documents/document_selection.dart';
import '../accounts/accounts_page.dart';
import '../../shared/widgets.dart';
import '../../shared/page_header.dart';
import '../../shared/section_tabs.dart';
import '../../shared/search_picker.dart';
import '../forms.dart';
import '../scanner.dart';
import 'student_form.dart';
import '../school/enrollment_panel.dart';
import '../school/report_panel.dart';

class StudentsPage extends StatefulWidget {
  final Api api;
  final JsonMap data;
  final String? studentId, activeDocumentId;
  final ValueChanged<String?> open;
  final VoidCallback changed;
  final ValueChanged<JsonMap> selectDocument;
  final ValueChanged<JsonMap> selectRequest;
  final Map<String, RequestDraft> requestDrafts;
  const StudentsPage({
    super.key,
    required this.api,
    required this.data,
    required this.open,
    required this.changed,
    required this.selectDocument,
    required this.selectRequest,
    required this.requestDrafts,
    this.studentId,
    this.activeDocumentId,
  });
  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  static const sections = [
    'Documentos',
    'Dados do aluno',
    'Matrículas',
    'Solicitações',
    'Boletim e frequência',
  ];
  String search = '', tab = 'Documentos';
  bool onlyPending = false;
  final searchController = TextEditingController();
  final studentsSelection = RecordSelection(),
      documentsSelection = RecordSelection();
  @override
  void dispose() {
    searchController.dispose();
    studentsSelection.dispose();
    documentsSelection.dispose();
    super.dispose();
  }

  late Future<JsonMap>? detail;
  bool working = false;
  bool get canManage =>
      widget.data['session']['user']['role'] == 'admin' ||
      widget.data['session']['user']['department'] == 'secretaria';
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant StudentsPage old) {
    super.didUpdateWidget(old);
    if (old.data['session']['user']['id'] !=
        widget.data['session']['user']['id']) {
      searchController.clear();
      studentsSelection.clear();
      search = '';
      onlyPending = false;
    }
    if (old.studentId != widget.studentId ||
        !mapEquals(old.data, widget.data)) {
      reload();
    }
    if (old.studentId != widget.studentId) {
      documentsSelection.ids.clear();
      tab = 'Documentos';
    }
  }

  void reload() {
    detail = widget.studentId == null
        ? null
        : widget.api
              .get('students/${widget.studentId}')
              .then((v) => JsonMap.from(v));
  }

  Future<void> refresh() async {
    if (mounted) setState(reload);
    widget.changed();
  }

  Future<void> action(Future<void> Function() fn) async {
    if (working) return;
    setState(() => working = true);
    try {
      await fn();
      await refresh();
    } catch (e) {
      if (mounted) feedbackError(context, e);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Widget title(String name, List<Widget> actions) =>
      PageHeader(title: name, actions: actions);

  @override
  Widget build(BuildContext c) {
    if (widget.studentId == null) return directory();
    return FutureBuilder<JsonMap>(
      future: detail,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${s.error}'),
                const SizedBox(height: 16),
                button('Voltar às pastas', () => widget.open(null)),
              ],
            ),
          );
        }
        return dossier(s.data!);
      },
    );
  }

  Future<void> bulkStudents(List<JsonMap> students, String action) async {
    try {
      final fields = <String, dynamic>{};
      final key = action == 'enroll' ? 'class_group' : 'template';
      final rows = List<JsonMap>.from(
        widget.data[action == 'enroll' ? 'classes' : 'templates'],
      ).where((v) => v['archived'] == 0);
      final id = await pickChoice(
        context,
        title: action == 'enroll' ? 'Matricular alunos' : 'Aplicar modelo',
        choices: [
          for (final r in rows)
            SearchChoice(
              r['id'],
              r['name'],
              description: action == 'enroll'
                  ? "${r['course_name']} · ${r['period_label']}"
                  : '',
            ),
        ],
      );
      if (id == null || !mounted) return;
      fields[key] = id;
      await widget.api.send('POST', 'bulk', {
        'resource': 'students',
        'action': action,
        'fields': fields,
        'items': [
          for (final row in students.where(
            (r) => studentsSelection.ids.contains(r['id']),
          ))
            {'id': row['id'], 'revision': row['revision']},
        ],
      });
      if (mounted) {
        studentsSelection.clear();
        widget.changed();
      }
    } catch (e) {
      if (mounted) feedbackError(context, e);
    }
  }

  Widget directory() {
    final all = List<JsonMap>.from(widget.data['students']);
    final query = normalizeSearch(search);
    final list = all.where((p) {
      final label = normalizeSearch(
        '${p['name']} ${p['registration'] ?? ''} ${p['class_label'] ?? ''}',
      );
      final missing =
          (p['required_count'] as int) -
          (p['verified_count'] as int) +
          (p['data_pending_count'] as int? ?? 0);
      return label.contains(query) && (!onlyPending || missing > 0);
    }).toList();
    final order = list.map((p) => p['id'] as String).toList();
    return SelectionScope(
      selection: studentsSelection,
      order: order,
      builder: (c) => PageLayout(
        header: title('Pastas de alunos', [
          if (canManage)
            button(
              'Cadastrar aluno',
              () => action(() async {
                final id = await editStudent(context, widget.api);
                if (id != null && mounted) widget.open(id);
              }),
              icon: FLucideIcons.userPlus,
              primary: true,
            ),
          IconButton(
            tooltip: 'Atualizar pastas',
            onPressed: widget.changed,
            icon: const Icon(FLucideIcons.refreshCw, size: 20),
          ),
        ]),
        children: [
          Row(
            children: [
              Expanded(
                child: FTextField(
                  hint: MediaQuery.sizeOf(c).width < 560
                      ? 'Buscar alunos'
                      : 'Buscar por nome, matrícula ou turma',
                  control: FTextFieldControl.managed(
                    controller: searchController,
                    onChange: (v) {
                      studentsSelection.clear();
                      setState(() => search = v.text);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Com pendências'),
                selected: onlyPending,
                onSelected: (value) {
                  studentsSelection.clear();
                  setState(() => onlyPending = value);
                },
              ),
            ],
          ),
          if (canManage && list.isNotEmpty)
            SelectionToolbar(
              selection: studentsSelection,
              order: order,
              actions: [
                TextButton(
                  onPressed: () => bulkStudents(list, 'enroll'),
                  child: const Text('Matricular'),
                ),
                TextButton(
                  onPressed: () => bulkStudents(list, 'template'),
                  child: const Text('Aplicar modelo'),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Expanded(
            child: all.isEmpty
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            canManage
                                ? 'Nenhum aluno cadastrado'
                                : 'Nenhum aluno vinculado',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!canManage)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Peça à administração para vincular o aluno à sua conta.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                : list.isEmpty
                ? const Center(
                    child: Text('Nenhum aluno encontrado para esta busca.'),
                  )
                : ListView.separated(
                    key: const PageStorageKey('students-directory'),
                    itemCount: list.length,
                    separatorBuilder: (_, i) => const PixelDivider(),
                    itemBuilder: (c, i) {
                      final p = list[i];
                      final received = p['received_count'] as int;
                      final required = p['required_count'] as int;
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: Theme.of(c)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: Text(
                            p['name']
                                .toString()
                                .trim()
                                .split(RegExp(r'\s+'))
                                .take(2)
                                .map((word) => word[0])
                                .join(),
                            style: Theme.of(c).textTheme.labelSmall,
                          ),
                        ),
                        title: Text(
                          p['name'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle:
                            p['registration'] == null &&
                                p['class_label'] == null
                            ? null
                            : Text(
                                [
                                  p['registration'],
                                  p['class_label'],
                                ].whereType<String>().join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (required > 0)
                              Tooltip(
                                message:
                                    '$received de $required documentos recebidos',
                                child: Text(
                                  '$received/$required',
                                  style: Theme.of(c).textTheme.bodySmall,
                                ),
                              ),
                            const SizedBox(width: 8),
                            const Icon(FLucideIcons.chevronRight, size: 16),
                          ],
                        ),
                        onTap: () {
                          if (!canManage ||
                              !studentsSelection.intercept(p['id'], order)) {
                            studentsSelection.clear();
                            widget.open(p['id']);
                          }
                        },
                        onLongPress: canManage
                            ? () => studentsSelection.toggle(p['id'], order)
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget dossier(JsonMap p) {
    final requirements = List<JsonMap>.from(p['requirements']);
    final docs = List<JsonMap>.from(p['documents']);
    final filed = {
      for (final r in requirements)
        for (final d in r['documents'] as List) d['id'] as String,
    };
    final other = docs.where((d) => !filed.contains(d['id'])).toList();
    final order = [...filed, for (final d in other) d['id'] as String];
    final docTools = DocumentSelection(
      api: widget.api,
      selection: documentsSelection,
      documents: docs,
      folders: List<JsonMap>.from(widget.data['folders']),
      changed: widget.changed,
      review: canManage,
    );
    final received = requirements
        .where((r) => (r['documents'] as List).isNotEmpty)
        .length;
    final verified = requirements
        .where((r) => r['status'] == 'Conferido')
        .length;
    final inlineStatus = MediaQuery.sizeOf(context).width >= 900;
    Widget fileRow(JsonMap d, String metadata) {
      final id = d['id'] as String;
      return ListTile(
        leading: recordCheck(
          documentsSelection,
          id,
          order,
          icon: const Icon(FLucideIcons.fileText, size: 18),
        ),
        title: Text(d['name'], maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(metadata, maxLines: 1, overflow: TextOverflow.ellipsis),
        selected:
            documentsSelection.ids.contains(id) ||
            widget.activeDocumentId == id,
        onTap: () {
          if (!documentsSelection.intercept(id, order)) {
            widget.selectDocument(d);
          }
        },
        onLongPress: () => documentsSelection.toggle(id, order),
      );
    }

    return SelectionScope(
      selection: documentsSelection,
      order: order,
      onDelete: () => docTools.apply(context, 'delete'),
      builder: (c) => PageLayout(
        header: PageHeader(
          title: p['name'],
          leading: IconButton(
            onPressed: () => widget.open(null),
            tooltip: 'Voltar às pastas de alunos',
            icon: const Icon(FLucideIcons.arrowLeft, size: 18),
          ),
          subtitle: [
            if (p['registration'] != null) p['registration'],
            List<JsonMap>.from(widget.data['students'])
                .where((student) => student['id'] == p['id'])
                .firstOrNull?['class_label'],
          ].whereType<String>().join(' · '),
          actions: [
            if (widget.data['session']['user']['role'] == 'admin')
              button('Criar acesso', () async {
                await openEditor<bool>(
                  context,
                  AccountForm(
                    api: widget.api,
                    students: [p],
                    preset: {
                      'name': p['name'],
                      'role': 'aluno',
                      'students': [p['id']],
                    },
                    provisionStudent: p['id'],
                  ),
                );
              }, icon: FLucideIcons.userPlus),

            if (canManage)
              button(
                'Editar dados',
                () => action(() async {
                  await editStudent(context, widget.api, student: p);
                }),
                icon: FLucideIcons.userRoundPen,
              ),
            if (canManage)
              button(
                'Aplicar modelo',
                working ? null : () => applyTemplate(p),
                icon: FLucideIcons.files,
              ),
          ],
        ),
        children: [
          SectionTabs(
            value: tab,
            items: sections,
            onChanged: (v) => setState(() => tab = v),
          ),
          const PixelDivider(),
          const SizedBox(height: 8),
          loadingLine(working),
          Expanded(
            child: tab == 'Dados do aluno'
                ? studentData(p)
                : tab == 'Matrículas'
                ? EnrollmentPanel(
                    api: widget.api,
                    student: p,
                    data: widget.data,
                    changed: widget.changed,
                  )
                : tab == 'Boletim e frequência'
                ? ReportPanel(
                    api: widget.api,
                    student: p,
                    user: JsonMap.from(widget.data['session']['user']),
                  )
                : tab == 'Solicitações'
                ? studentRequests(p)
                : ListView(
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          button(
                            'Adicionar documento',
                            working ? null : () => upload(p),
                            icon: FLucideIcons.upload,
                            primary: true,
                          ),
                          button(
                            'Digitalizar',
                            working ? null : () => upload(p, scanImages: true),
                            icon: FLucideIcons.scanLine,
                          ),
                          if (canManage)
                            button(
                              'Solicitar outro documento',
                              working ? null : () => addRequirement(p),
                              icon: FLucideIcons.listPlus,
                            ),
                        ],
                      ),
                      if (docs.isNotEmpty) docTools,
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(
                              '$received de ${requirements.length} recebidos',
                            ),
                            Text(
                              '$verified ${verified == 1 ? 'conferido' : 'conferidos'}',
                            ),
                            Text(
                              '${requirements.length - received} ainda não enviados',
                            ),
                            if ((p['data_pending_count'] as int? ?? 0) > 0)
                              Text(
                                '${p['data_pending_count']} informações a preencher',
                              ),
                          ],
                        ),
                      ),
                      if (requirements.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            'Nenhum documento exigido nesta pasta. Você pode adicionar arquivos ou solicitar documentos específicos.',
                          ),
                        ),
                      for (final r in requirements) ...[
                        ListTile(
                          leading: Icon(
                            r['status'] == 'Conferido'
                                ? FLucideIcons.circleCheck
                                : (r['documents'] as List).isEmpty
                                ? FLucideIcons.circleDashed
                                : FLucideIcons.fileCheck,
                            size: 18,
                          ),
                          title: Text(
                            r['type'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: inlineStatus
                              ? null
                              : Align(
                                  alignment: Alignment.centerLeft,
                                  child: badge(r['status']),
                                ),
                          onTap: working
                              ? null
                              : () {
                                  final files = List<JsonMap>.from(
                                    r['documents'],
                                  );
                                  if (files.isEmpty) {
                                    upload(p, type: r['type']);
                                  } else {
                                    widget.selectDocument(files.first);
                                  }
                                },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (inlineStatus) badge(r['status']),
                              if (canManage)
                                PopupMenuButton<String>(
                                  tooltip: 'Opções de ${r['type']}',
                                  onSelected: (_) => action(() async {
                                    if (await confirm(
                                      context,
                                      'Retirar “${r['type']}” da lista esperada? Os arquivos enviados serão preservados.',
                                    )) {
                                      await widget.api.send(
                                        'DELETE',
                                        'students/${p['id']}/requirements/${r['id']}',
                                      );
                                    }
                                  }),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'remove',
                                      child: Text('Não exigir este documento'),
                                    ),
                                  ],
                                )
                              else
                                Icon(
                                  (r['documents'] as List).isEmpty
                                      ? FLucideIcons.plus
                                      : FLucideIcons.chevronRight,
                                  size: 16,
                                ),
                            ],
                          ),
                        ),
                        for (final d in List<JsonMap>.from(r['documents']))
                          fileRow(
                            d,
                            '${size(d['size'])} · ${date(d['created'])}',
                          ),
                        const PixelDivider(),
                      ],
                      if (other.isNotEmpty) ...[
                        sectionHeading('Outros arquivos'),
                        for (final d in other)
                          fileRow(d, '${d['type']} · ${size(d['size'])}'),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> applyTemplate(JsonMap student) async {
    if (working) return;
    List<JsonMap> models;
    setState(() => working = true);
    try {
      models = List<JsonMap>.from(await widget.api.get('templates'))
          .where((m) => m['archived'] == 0)
          .toList();
    } catch (e) {
      if (mounted) feedbackError(context, e);
      return;
    } finally {
      if (mounted) setState(() => working = false);
    }
    if (!mounted) return;
    if (models.isEmpty) {
      feedback(
        context,
        'Crie um modelo em Modelos de pasta antes de aplicá-lo.',
      );
      return;
    }
    final selected = await pickChoice(
      context,
      title: 'Aplicar modelo à pasta',
      choices: [
        for (final m in models)
          SearchChoice(
            m['id'],
            m['name'],
            description:
                '${(m['documents'] as List).length} documentos · ${(m['fields']['extra'] as List).length} informações adicionais',
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final model = models.firstWhere((m) => m['id'] == selected);
    if (!await confirm(
      context,
      'Adicionar as exigências de “${model['name']}” à pasta? Os arquivos e valores já preenchidos serão preservados.',
    )) {
      return;
    }
    await action(() async {
      await widget.api.send('POST', 'students/${student['id']}/template', {
        'template': selected,
        'revision': student['revision'],
      });
    });
  }

  Widget studentData(JsonMap p) {
    final values = {
      'Nome completo': p['name'],
      'Matrícula': p['registration'],
      'Nascimento': p['birth_date'] == null || p['birth_date'] == ''
          ? null
          : DateFormat('dd/MM/yyyy').format(DateTime.parse(p['birth_date'])),
      'Nome social': p['social_name'],
      'Sexo informado': p['sex'],
      'Naturalidade': p['birthplace'],
      'Nacionalidade': p['nationality'],
      'Filiação': p['parentage'],
      'Endereço': p['address'],
      'Responsável': p['guardian'],
      'Telefone': p['phone'],
      'E-mail': p['email'],
      'Observações': p['notes'],
    };
    return ListView(
      children: [
        if (p['templateName'] != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Último modelo aplicado: ${p['templateName']}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        for (final e in [
          ...values.entries,
          ...JsonMap.from(p['extra']).entries,
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.key,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).hintColor,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  e.value == null || e.value == ''
                      ? 'Não informado'
                      : '${e.value}',
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 12),
                const PixelDivider(),
              ],
            ),
          ),
      ],
    );
  }

  Widget studentRequests(JsonMap p) => ListView(
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: button(
          'Nova solicitação',
          () async {
            final key = '${widget.api.profile}:${p['id']}';
            final sent = await showDialog<bool>(
              context: context,
              builder: (_) => RequestForm(
                api: widget.api,
                data: widget.data,
                draft: widget.requestDrafts.putIfAbsent(key, RequestDraft.new),
                folder: p['folder'],
                student: p['id'],
              ),
            );
            if (sent == true) widget.requestDrafts.remove(key);
            if (mounted) await refresh();
          },
          icon: FLucideIcons.plus,
          primary: true,
        ),
      ),
      const SizedBox(height: 20),
      if ((p['requests'] as List).isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Nenhuma solicitação vinculada a este aluno.'),
        ),
      for (final r in List<JsonMap>.from(p['requests']))
        ListTile(
          title: Text(r['subject']),
          subtitle: Text('${r['protocol']} · ${r['state']}'),
          onTap: () => widget.selectRequest(r),
        ),
    ],
  );
  Future<void> upload(JsonMap p, {String? type, bool scanImages = false}) =>
      action(() async {
        final bytes = scanImages ? await scan(context) : null;
        if (scanImages && bytes == null) return;
        if (!mounted) return;
        await uploadDialog(
          context,
          widget.api,
          List<JsonMap>.from(widget.data['folders']),
          p['folder'],
          bytes: bytes?.pdf,
          filename: scanImages ? 'Digitalização.pdf' : null,
          suggestedType: type ?? 'Outros documentos',
          fixedDestination: true,
          personName: p['name'],
          documentTypes: [
            for (final r in List<JsonMap>.from(p['requirements']))
              r['type'] as String,
            'Outros documentos',
          ],
        );
      });
  Future<void> addRequirement(JsonMap p) async {
    final c = TextEditingController();
    await showEditorDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Solicitar outro documento'),
        content: SizedBox(width: 440, child: field('Nome do documento', c)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          button(
            'Adicionar à lista',
            () => action(() async {
              await widget.api.send(
                'POST',
                'students/${p['id']}/requirements',
                {'type': c.text},
              );
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            primary: true,
          ),
        ],
      ),
    );
    c.dispose();
  }
}
