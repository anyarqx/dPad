import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:forui/forui.dart';

import '../../shared/api.dart';
import '../../shared/page_header.dart';
import '../../shared/search_picker.dart';
import '../../shared/section_tabs.dart';
import '../../shared/widgets.dart';

class MaintenancePage extends StatefulWidget {
  final Api api;
  final JsonMap data;
  final VoidCallback changed, restored;
  const MaintenancePage({
    super.key,
    required this.api,
    required this.data,
    required this.changed,
    required this.restored,
  });
  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  late Future<List<JsonMap>> backups = loadBackups();
  bool busy = false, confirming = false;
  String tab = 'Backups';
  int offset = 0;
  Future<JsonMap>? events;
  bool get testMode => widget.data['session']['test'] == true;

  Future<List<JsonMap>> loadBackups() async =>
      List<JsonMap>.from(await widget.api.get('maintenance/backups'));
  String? error;
  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> institution() async {
    final settings = JsonMap.from(await widget.api.get('institution'));
    final models = List<JsonMap>.from(await widget.api.get('templates'));
    if (!mounted) return;
    final name = TextEditingController(text: settings['name']);
    String? template = settings['document_template'];
    await showEditorDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Instituição'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  field('Nome da instituição', name),
                  SearchPicker(
                    label: 'Modelo documental padrão',
                    value: template ?? '',
                    choices: [
                      SearchChoice('', 'Sem modelo'),
                      for (final m in models.where((m) => m['archived'] == 0))
                        SearchChoice(m['id'], m['name']),
                    ],
                    onChanged: (v) =>
                        set(() => template = v.isEmpty ? null : v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            button('Salvar', () => Navigator.pop(c, true), primary: true),
          ],
        ),
      ),
    ).then((saved) async {
      if (saved == true) {
        await widget.api.send('PATCH', 'institution', {
          'name': name.text,
          'document_template': template,
          'revision': settings['revision'],
        });
      }
    });
    name.dispose();
    if (mounted) widget.changed();
  }

  Future<void> restore([String? backup]) async {
    final JsonMap result;
    if (backup != null) {
      result = await widget.api.send(
        'POST',
        'maintenance/backups/$backup/inspect',
      );
    } else {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      final bytes = picked?.files.single.bytes;
      if (bytes == null) return;
      result = await widget.api.uploadBackup(bytes);
    }
    if (!mounted) return;
    final copy = JsonMap.from(result['backup']);
    final before = JsonMap.from(result['replaces']),
        after = JsonMap.from(copy['counts']);
    const labels = {
      'students': 'Alunos',
      'class_groups': 'Turmas',
      'journals': 'Diários',
      'documents': 'Documentos',
      'requests': 'Solicitações',
    };
    final confirmation = TextEditingController();
    final route = DialogRoute<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Substituir dados da instalação'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("${copy['institution']} · ${date(copy['created'])}"),
              Text(
                testMode
                    ? 'Os registros atuais do ambiente de testes serão guardados em outro backup.'
                    : 'A instalação atual será guardada em outro backup. Entre novamente após restaurar.',
              ),
              const SizedBox(height: 12),
              for (final e in labels.entries)
                Text("${e.value}  ${before[e.key]} → ${after[e.key]}"),
              const SizedBox(height: 12),
              field('Digite RESTAURAR para confirmar', confirmation),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          ValueListenableBuilder(
            valueListenable: confirmation,
            builder: (_, value, _) => button(
              'Restaurar',
              value.text.trim() == 'RESTAURAR'
                  ? () => Navigator.pop(c, true)
                  : null,
              primary: true,
            ),
          ),
        ],
      ),
    );
    setState(() => confirming = true);
    final proceed = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    await route.completed;
    confirmation.dispose();
    if (mounted) setState(() => confirming = false);
    if (proceed != true) {
      await widget.api.send(
        'DELETE',
        'maintenance/inspections/${result['id']}',
      );
      return;
    }
    await widget.api.send('POST', "maintenance/restore/${result['id']}", {
      'confirmation': 'RESTAURAR',
    });
    widget.api.token = null;
    if (mounted) widget.restored();
  }

  void loadAudit([int start = 0]) => setState(() {
    offset = start;
    events = widget.api
        .get('maintenance/audit?offset=$offset')
        .then((value) => JsonMap.from(value));
  });

  Widget auditList() => FutureBuilder<JsonMap>(
    future: events,
    builder: (c, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${snapshot.error}'),
              button('Tentar novamente', () => loadAudit(offset)),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data!;
      final rows = List<JsonMap>.from(data['items']);
      if (rows.isEmpty && offset == 0) {
        return const Center(child: Text('Nenhuma operação registrada.'));
      }
      return Column(
        children: [
          Expanded(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const PixelDivider(),
              itemBuilder: (c, i) {
                final event = rows[i];
                final action = auditActions[event['action']] ?? event['action'];
                final resource =
                    auditResources[event['resource']] ?? event['resource'];
                return ListTile(
                  title: Text('$action · $resource'),
                  subtitle: Text(
                    '${event['actor_name']} · ${date(event['created'])}',
                  ),
                  trailing: event['target'] == null
                      ? null
                      : IconButton(
                          tooltip: 'Ver referência',
                          icon: const Icon(FLucideIcons.info),
                          onPressed: () => showDialog<void>(
                            context: c,
                            builder: (context) => AlertDialog(
                              title: const Text('Referência da operação'),
                              content: SelectableText(event['target']),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('Fechar'),
                                ),
                              ],
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
          if (offset > 0 || data['more'] == true)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: offset > 0 ? () => loadAudit(offset - 50) : null,
                  child: const Text('Anterior'),
                ),
                TextButton(
                  onPressed: data['more'] == true
                      ? () => loadAudit(offset + 50)
                      : null,
                  child: const Text('Próxima'),
                ),
              ],
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext c) => PageLayout(
    header: PageHeader(
      title: 'Manutenção',
      subtitle: testMode ? 'Ambiente de testes' : null,
      actions: [
        button(
          'Instituição',
          busy ? null : () => perform(institution),
          icon: FLucideIcons.settings,
        ),
        if (tab == 'Backups')
          button(
            'Gerar backup',
            busy
                ? null
                : () => perform(() async {
                    await widget.api.send('POST', 'maintenance/backups');
                    if (mounted) {
                      setState(() => backups = loadBackups());
                    }
                  }),
            primary: true,
            icon: FLucideIcons.plus,
          ),
        if (tab == 'Backups')
          button(
            'Importar backup',
            busy ? null : () => perform(() => restore()),
          ),
        if (tab == 'Auditoria')
          IconButton(
            tooltip: 'Atualizar auditoria',
            icon: const Icon(FLucideIcons.refreshCw),
            onPressed: () => loadAudit(),
          ),
      ],
    ),
    children: [
      SectionTabs(
        items: const ['Backups', 'Auditoria'],
        value: tab,
        onChanged: (value) {
          setState(() => tab = value);
          if (value == 'Auditoria') loadAudit();
        },
      ),
      loadingLine(busy && !confirming),
      if (error != null)
        Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
      Expanded(
        child: tab == 'Auditoria'
            ? auditList()
            : FutureBuilder<List<JsonMap>>(
                future: backups,
                builder: (c, s) {
                  if (s.hasError) return Center(child: Text('${s.error}'));
                  if (!s.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final rows = s.data!;
                  return rows.isEmpty
                      ? const Center(
                          child: Text('Nenhum backup nesta instalação.'),
                        )
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (c, i) {
                            final b = rows[i];
                            final bundled = b['bundled'] == true;
                            final allowed = b['test'] == testMode;
                            return ListTile(
                              title: Text(
                                bundled
                                    ? 'Banco fictício incluído'
                                    : "${b['institution']} · ${date(b['created'])}",
                              ),
                              subtitle: Text(
                                bundled
                                    ? allowed
                                          ? "${b['counts']['students']} alunos · ${b['counts']['class_groups']} turmas"
                                          : 'Disponível para restauração em um servidor iniciado com --test.'
                                    : "${b['counts']['documents']} documento(s) · ${size(b['size'])}",
                              ),
                              onTap: busy || !allowed
                                  ? null
                                  : () => perform(() => restore(b['id'])),
                              trailing: IconButton(
                                tooltip: 'Baixar backup',
                                icon: const Icon(FLucideIcons.download),
                                onPressed: busy
                                    ? null
                                    : () => perform(() async {
                                        final bytes = await widget.api.download(
                                          "maintenance/backups/${b['id']}/content",
                                        );
                                        await FilePicker.platform.saveFile(
                                          fileName: bundled
                                              ? 'banco-mock.zip'
                                              : "dPad-${b['id']}.zip",
                                          bytes: bytes,
                                        );
                                      }),
                              ),
                            );
                          },
                        );
                },
              ),
      ),
    ],
  );
}

const auditActions = {
  'create': 'Criação',
  'update': 'Alteração',
  'delete': 'Exclusão',
  'setup': 'Configuração inicial',
  'login': 'Entrada',
  'logout': 'Saída',
  'password': 'Troca de senha',
  'download': 'Download',
  'restore': 'Restauração',
  'load_sample': 'Carga inicial',
  'reset_sample': 'Reposição de dados fictícios',
  'apply': 'Aplicação',
  'review': 'Conferência',
  'actions': 'Mudança de estado',
  'account': 'Criação de acesso',
  'requirements': 'Alteração de exigência',
  'attendance': 'Lançamento de frequência',
  'grades': 'Lançamento de notas',
  'teachers': 'Atribuição docente',
  'template': 'Aplicação de modelo',
  'documents': 'Vínculo de documento',
  'enrollments': 'Matrícula',
  'components': 'Cadastro de componente',
  'assessments': 'Cadastro de avaliação',
  'lessons': 'Registro de aula',
  'action': 'Mudança de estado',
};
const auditResources = {
  'academic': 'Organização acadêmica',
  'accounts': 'Contas',
  'assessments': 'Avaliações',
  'auth': 'Acesso',
  'backups': 'Backups',
  'bulk': 'Operação em lote',
  'classes': 'Turmas',
  'courses': 'Cursos',
  'documents': 'Documentos',
  'enrollments': 'Matrículas',
  'folders': 'Pastas',
  'components': 'Componentes curriculares',
  'institution': 'Instituição',
  'journals': 'Diários',
  'justifications': 'Justificativas',
  'lessons': 'Aulas',
  'period-models': 'Modelos de períodos',
  'requests': 'Solicitações',
  'schedule': 'Horários',
  'students': 'Alunos',
  'subjects': 'Disciplinas',
  'teachers': 'Professores',
  'templates': 'Modelos de pasta',
};
