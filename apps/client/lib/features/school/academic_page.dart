import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../shared/api.dart';
import '../../shared/widgets.dart';
import '../../shared/page_header.dart';
import '../../shared/section_tabs.dart';
import '../../shared/search_picker.dart';
import 'academic_forms.dart';
import 'schedule_panel.dart';
import '../accounts/accounts_page.dart';

class AcademicPage extends StatefulWidget {
  final Api api;
  final JsonMap data;
  final String? scheduleGroup;
  const AcademicPage({
    super.key,
    required this.api,
    required this.data,
    this.scheduleGroup,
  });
  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> {
  Future<dynamic>? pending;
  late String tab = widget.scheduleGroup == null ? 'Matrizes' : 'Horários';
  late String? groupId = widget.scheduleGroup;
  bool get canConfigure {
    final user = widget.data['session']['user'];
    return user['role'] == 'admin' ||
        ['secretaria', 'coordenacao'].contains(user['department']);
  }

  @override
  void didUpdateWidget(covariant AcademicPage old) {
    super.didUpdateWidget(old);
    if (widget.scheduleGroup != old.scheduleGroup &&
        widget.scheduleGroup != null) {
      groupId = widget.scheduleGroup;
      tab = 'Horários';
    }
  }

  Widget schedules() {
    final groups = List<JsonMap>.from(widget.data['classes']);
    final group =
        groups.where((g) => g['id'] == groupId).firstOrNull ??
        groups.where((g) => g['archived'] == 0).firstOrNull ??
        groups.firstOrNull;
    if (group == null) {
      return const Center(
        child: Text(
          'Cadastre uma turma em Cursos e turmas para ver o horário.',
        ),
      );
    }
    String label(JsonMap g) =>
        "${g['name']} · ${g['course_name']}${g['archived'] == 0 ? '' : ' · Arquivada'}";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (groups.length == 1)
          readOnlyValue('Turma', Text(label(group)))
        else
          SizedBox(
            width: 430,
            child: SearchPicker(
              label: 'Turma',
              value: group['id'],
              hint: 'Buscar por turma, curso ou ano',
              choices: [
                for (final g in groups)
                  SearchChoice(
                    g['id'],
                    label(g),
                    description:
                        "${g['school_year']} · ${g['shift']} · ${g['period_label']}",
                  ),
              ],
              onChanged: (id) => setState(() => groupId = id),
            ),
          ),
        Expanded(
          child: SchedulePanel(
            key: ValueKey(group['id']),
            api: widget.api,
            group: group,
            configure: group['archived'] == 0,
            otherClasses: [
              for (final target in groups)
                if (target['archived'] == 0 &&
                    target['id'] != group['id'] &&
                    target['course'] == group['course'] &&
                    (target['grade'] as String).toLowerCase() ==
                        (group['grade'] as String).toLowerCase() &&
                    target['school_year'] == group['school_year'])
                  target,
            ],
          ),
        ),
      ],
    );
  }

  String? course;
  void load() {
    pending = widget.api.get('academic/catalog');
  }

  void refresh() {
    if (mounted) setState(load);
  }

  Future<void> subject([JsonMap? old]) async {
    if (await academicEditor(
      context,
      widget.api,
      title: old == null ? 'Cadastrar disciplina' : 'Editar disciplina',
      path: old == null ? 'subjects' : 'subjects/${old['id']}',
      method: old == null ? 'POST' : 'PATCH',
      initial: old ?? {},
      fields: const [
        AcademicField(
          'name',
          'Nome da disciplina *',
          tip: 'Nome completo, reutilizado nas matrizes de diferentes cursos.',
        ),
        AcademicField(
          'code',
          'Código',
          tip: 'Identificador curricular, se a instituição utiliza.',
        ),
      ],
    )) {
      refresh();
    }
  }

  Future<void> component(JsonMap data, [JsonMap? old]) async {
    var subjects = List<JsonMap>.from(data['subjects']);
    final courses = List<JsonMap>.from(widget.data['courses'])
        .where((c) => c['archived'] == 0)
        .toList();
    if (courses.isEmpty) {
      feedback(context, 'Cadastre um curso antes de montar a matriz.');
      return;
    }
    if (subjects.isEmpty) {
      await subject();
      if (!mounted) return;
      final catalog = await (pending ??= widget.api.get('academic/catalog'));
      if (!mounted) return;
      subjects = List<JsonMap>.from(catalog['subjects']);
      if (subjects.isEmpty) return;
    }
    if (await academicEditor(
      context,
      widget.api,
      title: old == null
          ? 'Adicionar componente à matriz'
          : 'Editar componente',
      path: old == null ? 'components' : 'components/${old['id']}',
      method: old == null ? 'POST' : 'PATCH',
      initial:
          old ??
          {
            'course':
                course ?? (courses.length == 1 ? courses.single['id'] : null),
          },
      fields: [
        AcademicField(
          'course',
          'Curso e modalidade',
          options: {
            for (final c in courses) c['id']: '${c['name']} · ${c['modality']}',
          },
        ),
        const AcademicField(
          'phase',
          'Fase / etapa *',
          tip: 'Exemplo: Fase 2 ou 1º semestre. Uma nova fase recebe seus próprios componentes.',
        ),
        AcademicField(
          'subject',
          'Disciplina',
          options: {for (final s in subjects) s['id']: s['name']},
        ),
        const AcademicField(
          'hours',
          'Carga horária em horas-relógio *',
          integer: true,
          tip: 'Total previsto nesta fase em horas de 60 minutos. Exemplo: 40.',
        ),
        const AcademicField(
          'lesson_minutes',
          'Duração da hora-aula em minutos *',
          integer: true,
          tip: 'Exemplo: 45 no horário fornecido. Não confunda hora-aula com hora-relógio.',
        ),
      ],
    )) {
      refresh();
    }
  }

  Future<void> teacher(List<JsonMap> subjects, [JsonMap? old]) async {
    if (await academicEditor(
      context,
      widget.api,
      title: old == null ? 'Cadastrar professor' : 'Editar professor',
      path: old == null ? 'teachers' : 'teachers/${old['id']}',
      method: old == null ? 'POST' : 'PATCH',
      initial: old ?? {},
      fields: [
        const AcademicField('name', 'Nome completo *'),
        const AcademicField(
          'staff_code',
          'Registro funcional',
          hint: 'Opcional',
        ),
        AcademicField(
          'subjects',
          'Disciplinas',
          multiple: true,
          options: {for (final s in subjects) s['id']: s['name']},
        ),
        const AcademicField('qualification', 'Formação', lines: 2),
        const AcademicField('phone', 'Telefone profissional'),
        const AcademicField('email', 'E-mail profissional'),
      ],
    )) {
      refresh();
    }
  }

  Future<void> createAccess(JsonMap teacher) async {
    final saved = await openEditor<bool>(
      context,
      AccountForm(
        api: widget.api,
        students: const [],
        preset: {'name': teacher['name'], 'role': 'professor'},
        provisionTeacher: teacher['id'],
      ),
    );
    if (saved == true) refresh();
  }

  @override
  Widget build(BuildContext c) => !canConfigure
      ? const Center(
          child: Text('Organização acadêmica exige secretaria ou coordenação.'),
        )
      : PageLayout(
          header: const PageHeader(title: 'Organização acadêmica'),
          children: [
            SectionTabs(
              value: tab,
              items: const [
                'Matrizes',
                'Disciplinas',
                'Professores',
                'Horários',
              ],
              onChanged: (v) => setState(() => tab = v),
            ),
            const SizedBox(height: 16),
            Expanded(child: tab == 'Horários' ? schedules() : catalogContent()),
          ],
        );

  Widget catalogContent() => FutureBuilder<dynamic>(
    future: pending ??= widget.api.get('academic/catalog'),
    builder: (c, s) {
      if (s.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [Text('${s.error}'), button('Tentar novamente', refresh)],
          ),
        );
      }
      if (!s.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = JsonMap.from(s.data),
          subjects = List<JsonMap>.from(data['subjects']),
          components = List<JsonMap>.from(data['components']),
          teachers = List<JsonMap>.from(data['teachers']);
      final courses = List<JsonMap>.from(widget.data['courses']);
      final subjectNames = {
        for (final subject in subjects) subject['id']: subject['name'],
      };
      final (label, onCreate, empty) = switch (tab) {
        'Disciplinas' => (
          'Cadastrar disciplina',
          () => subject(),
          'Nenhuma disciplina cadastrada.',
        ),
        'Professores' => (
          'Cadastrar professor',
          () => teacher(subjects),
          'Nenhum professor cadastrado.',
        ),
        _ => (
          'Adicionar componente',
          () => component(data),
          'Nenhum componente para este curso.',
        ),
      };
      final rows = switch (tab) {
        'Disciplinas' => [
          for (final d in subjects)
            ListTile(
              leading: const Icon(FLucideIcons.bookOpen, size: 18),
              title: Text(d['name']),
              subtitle: Text(
                [
                  if (d['code'] != '') d['code'],
                  for (final t in teachers)
                    if ((t['subjects'] as List).contains(d['id'])) t['name'],
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(FLucideIcons.pencil, size: 16),
              onTap: () => subject(d),
            ),
        ],
        'Professores' => [
          for (final t in teachers)
            ListTile(
              leading: const Icon(FLucideIcons.userRound, size: 18),
              title: Text(t['name']),
              subtitle: Text(
                [
                  for (final id in t['subjects']) ?subjectNames[id],
                  if (t['login'] == null)
                    'Sem conta de acesso'
                  else if (t['access_enabled'] == 0)
                    'Acesso desativado'
                  else
                    t['login'],
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing:
                  t['login'] == null &&
                      widget.data['session']['user']['role'] == 'admin'
                  ? IconButton(
                      tooltip: 'Criar acesso para ${t['name']}',
                      onPressed: () => createAccess(t),
                      icon: const Icon(FLucideIcons.userPlus, size: 18),
                    )
                  : const Icon(FLucideIcons.pencil, size: 16),
              onTap: () => teacher(subjects, t),
            ),
        ],
        _ => [
          for (final k in courses.where(
            (k) => course == null || k['id'] == course,
          ))
            for (final phase
                in components
                    .where((m) => m['course'] == k['id'])
                    .map((m) => m['phase'])
                    .toSet()) ...[
              sectionHeading(
                "${k['name']} · $phase",
                description: k['modality'],
              ),
              for (final m in components.where(
                (m) => m['course'] == k['id'] && m['phase'] == phase,
              ))
                ListTile(
                  title: Text(m['subject_name']),
                  subtitle: Text(
                    "${m['hours']} h · Aulas de ${m['lesson_minutes']} min",
                  ),
                  trailing: const Icon(FLucideIcons.pencil, size: 16),
                  onTap: () => component(data, m),
                ),
            ],
        ],
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              button(label, onCreate, icon: FLucideIcons.plus, primary: true),
              if (tab == 'Matrizes' && courses.length > 1)
                SizedBox(
                  width: 330,
                  child: selector('Curso', course ?? '', [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Todos os cursos'),
                    ),
                    for (final k in courses)
                      DropdownMenuItem(
                        value: k['id'] as String,
                        child: Text(k['name']),
                      ),
                  ], (v) => setState(() => course = v == '' ? null : v)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: rows.isEmpty
                ? Center(child: Text(empty))
                : ListView.separated(
                    itemCount: rows.length,
                    itemBuilder: (_, index) => rows[index],
                    separatorBuilder: (_, _) => const PixelDivider(),
                  ),
          ),
        ],
      );
    },
  );
}
