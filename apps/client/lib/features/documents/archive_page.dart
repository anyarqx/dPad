import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../shared/api.dart';
import '../../shared/folders.dart';
import '../../shared/folder_breadcrumbs.dart';
import '../../shared/widgets.dart';
import '../../shared/page_header.dart';
import '../../shared/search_picker.dart';
import '../forms.dart';
import '../scanner.dart';
import 'document_selection.dart';
import '../../shared/record_selection.dart';

class ArchivePage extends StatefulWidget {
  final Api api;
  final JsonMap data;
  final String? folderId, activeDocumentId;
  final ValueChanged<String?> openFolder;
  final ValueChanged<JsonMap> selectDocument;
  final VoidCallback changed;
  final Future<void> Function(JsonMap) assignDocument,
      registerStudent,
      editDocument;
  const ArchivePage({
    super.key,
    required this.api,
    required this.data,
    this.folderId,
    this.activeDocumentId,
    required this.openFolder,
    required this.selectDocument,
    required this.changed,
    required this.assignDocument,
    required this.registerStudent,
    required this.editDocument,
  });
  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  String search = '';
  final selection = RecordSelection();
  final searchFocus = FocusNode();
  final searchController = TextEditingController();
  @override
  void dispose() {
    searchController.dispose();
    searchFocus.dispose();
    selection.dispose();
    super.dispose();
  }

  bool working = false;
  @override
  void didUpdateWidget(covariant ArchivePage old) {
    super.didUpdateWidget(old);
    if (old.folderId != widget.folderId) {
      search = '';
      selection.ids.clear();
      searchController.clear();
    }
  }

  List<JsonMap> get folders {
    final assigned = List<JsonMap>.from(widget.data['students'])
        .map((p) => p['folder'])
        .toSet();
    return List<JsonMap>.from(widget.data['folders'])
        .where((f) => !assigned.contains(f['id']))
        .toList();
  }

  String folderPath(String id) => folderLocation(id, folders);

  Future<void> action(Future<void> Function() fn) async {
    if (working) return;
    setState(() => working = true);
    try {
      await fn();
      widget.changed();
    } catch (e) {
      if (mounted) feedbackError(context, e);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<JsonMap?> editFolder({JsonMap? old, bool open = true}) async {
    final name = TextEditingController(text: old?['name']);
    String? parent = old == null ? widget.folderId : old['parent'];
    final invalid = <String>{if (old != null) old['id']};
    bool added = true;
    while (added) {
      added = false;
      for (final f in folders) {
        if (invalid.contains(f['parent']) && invalid.add(f['id'])) added = true;
      }
    }
    final destinations = folders
        .where(
          (f) =>
              !invalid.contains(f['id']) &&
              (old == null || f['area'] == old['area']),
        )
        .toList();
    bool saving = false;
    String? error;
    final result = await showEditorDialog<JsonMap>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(old == null ? 'Nova pasta' : 'Editar pasta'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  field('Nome da pasta', name, hint: 'Ex.: Atas e reuniões'),
                  selector('Dentro de', parent ?? '', [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Raiz do arquivo'),
                    ),
                    for (final f in destinations)
                      DropdownMenuItem(
                        value: f['id'] as String,
                        child: Text(folderPath(f['id'])),
                      ),
                  ], (v) => set(() => parent = v == '' ? null : v)),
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
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            button(
              'Salvar pasta',
              saving
                  ? null
                  : () async {
                      set(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final saved = await widget.api.send(
                          old == null ? 'POST' : 'PATCH',
                          old == null ? 'folders' : 'folders/${old['id']}',
                          {
                            'name': name.text,
                            'parent': parent,
                            if (old != null) 'revision': old['revision'],
                          },
                        );
                        if (c.mounted) Navigator.pop(c, JsonMap.from(saved));
                      } catch (e) {
                        if (c.mounted) set(() => error = e.toString());
                      } finally {
                        if (c.mounted) set(() => saving = false);
                      }
                    },
              primary: true,
              loading: saving,
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (result != null && mounted) {
      widget.changed();
      if (open) widget.openFolder(result['id']);
    }
    return result;
  }

  Future<void> upload({bool scanImages = false}) async {
    try {
      final destination = folders.isEmpty
          ? await editFolder(open: false)
          : null;
      if (!mounted || (folders.isEmpty && destination == null)) return;
      final bytes = scanImages ? await scan(context) : null;
      if (scanImages && bytes == null) return;
      if (!mounted) return;
      final saved = await uploadDialog(
        context,
        widget.api,
        destination == null ? folders : [destination],
        destination?['id'] ?? widget.folderId,
        bytes: bytes?.pdf,
        filename: scanImages ? 'Digitalização.pdf' : null,
        fixedDestination: widget.folderId != null,
      );
      if (saved == true) widget.changed();
    } catch (e) {
      if (mounted) feedbackError(context, e);
    }
  }

  @override
  Widget build(BuildContext c) {
    final all = folders;
    final folderById = {for (final f in all) f['id']: f};
    final current = folderById[widget.folderId];
    final term = normalizeSearch(search);
    final rootFolders = {
      for (final f in all)
        if (!folderById.containsKey(f['parent'])) f['id'],
    };
    final childFolders = all
        .where(
          (f) =>
              (widget.folderId == null
                  ? (term.isNotEmpty || rootFolders.contains(f['id']))
                  : f['parent'] == widget.folderId) &&
              normalizeSearch(f['name'].toString()).contains(term),
        )
        .toList();
    final documents = List<JsonMap>.from(widget.data['documents']);
    final childrenPerFolder = <String, int>{};
    final filesPerFolder = <String, int>{};
    for (final f in all) {
      if (f['parent'] case final String id) {
        childrenPerFolder.update(id, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    for (final d in documents) {
      filesPerFolder.update(d['folder'], (n) => n + 1, ifAbsent: () => 1);
    }
    bool folderIsEmpty(String id) =>
        !childrenPerFolder.containsKey(id) && !filesPerFolder.containsKey(id);
    final adoptable = {
      for (final f in all)
        if (f['parent'] == null && !childrenPerFolder.containsKey(f['id']))
          f['id'],
    };
    final manager =
        widget.data['session']['user']['role'] == 'admin' ||
        widget.data['session']['user']['department'] == 'secretaria';
    final docs = documents
        .where(
          (d) =>
              folderById.containsKey(d['folder']) &&
              (widget.folderId == null
                  ? (term.isNotEmpty || rootFolders.contains(d['folder']))
                  : d['folder'] == widget.folderId) &&
              normalizeSearch('${d['name']} ${d['type']}').contains(term),
        )
        .toList();
    if (widget.folderId != null && current == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Esta pasta não está disponível.'),
            button('Voltar ao arquivo', () => widget.openFolder(null)),
          ],
        ),
      );
    }
    final order = docs.map((d) => d['id'] as String).toList();
    final tools = DocumentSelection(
      api: widget.api,
      selection: selection,
      documents: docs,
      folders: List<JsonMap>.from(widget.data['folders']),
      changed: widget.changed,
      review: manager,
    );
    Widget folderRow(JsonMap f) => ListTile(
      leading: const SizedBox(
        width: 54,
        child: Align(
          alignment: Alignment.centerRight,
          child: Icon(FLucideIcons.folder, size: 22),
        ),
      ),
      title: Text(f['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (current == null && f['area_name'] != null) f['area_name'],
          if (folderIsEmpty(f['id'])) 'Pasta vazia',
          if (childrenPerFolder[f['id']] case final int count)
            '$count ${count == 1 ? 'subpasta' : 'subpastas'}',
          if (filesPerFolder[f['id']] case final int count)
            '$count ${count == 1 ? 'arquivo' : 'arquivos'}',
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => widget.openFolder(f['id']),
      trailing: PopupMenuButton<String>(
        tooltip: 'Opções da pasta ${f['name']}',
        onSelected: (v) async {
          if (v == 'edit') {
            editFolder(old: f);
          } else {
            final accepted = await confirm(
              context,
              'Excluir a pasta vazia “${f['name']}”?',
            );
            if (accepted && mounted) {
              await action(() async {
                await widget.api.send('DELETE', 'folders/${f['id']}');
              });
            }
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Renomear / mover')),
          PopupMenuItem(
            enabled: folderIsEmpty(f['id']),
            value: 'delete',
            child: const Text('Excluir pasta vazia'),
          ),
        ],
      ),
    );

    Widget documentRow(JsonMap d) => ListTile(
      leading: recordCheck(
        selection,
        d['id'],
        order,
        icon: Icon(
          d['mime'] == 'application/pdf'
              ? FLucideIcons.fileText
              : FLucideIcons.image,
          size: 22,
        ),
      ),
      title: Text(d['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${d['type']} · ${size(d['size'])}${current == null ? ' · ${folderPath(d['folder'])}' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      selected:
          selection.ids.contains(d['id']) || widget.activeDocumentId == d['id'],
      onLongPress: () => selection.toggle(d['id'], order),
      onTap: () {
        if (!selection.intercept(d['id'], order)) {
          widget.selectDocument(d);
        }
      },
      trailing:
          manager &&
              ((widget.data['students'] as List).isNotEmpty ||
                  adoptable.contains(d['folder']))
          ? PopupMenuButton<String>(
              tooltip: 'Vincular ${d['name']}',
              onSelected: (v) => v == 'existing'
                  ? widget.assignDocument(d)
                  : widget.registerStudent(d),
              itemBuilder: (_) => [
                if ((widget.data['students'] as List).isNotEmpty)
                  const PopupMenuItem(
                    value: 'existing',
                    child: Text('Vincular a aluno cadastrado'),
                  ),
                if (adoptable.contains(d['folder']))
                  const PopupMenuItem(
                    value: 'folder',
                    child: Text('Cadastrar aluno com esta pasta'),
                  ),
              ],
            )
          : null,
    );

    return SelectionScope(
      selection: selection,
      order: order,
      onSearch: searchFocus.requestFocus,
      onDelete: () => tools.apply(context, 'delete'),
      onUp: current == null ? null : () => widget.openFolder(current['parent']),
      onRename: () {
        final item = docs
            .where((d) => selection.ids.contains(d['id']))
            .firstOrNull;
        if (item != null) widget.editDocument(item);
      },
      builder: (c) => PageLayout(
        header: PageHeader(
          title: 'Arquivo',
          titleContent: Row(
            children: [
              Expanded(
                child: FolderBreadcrumbs(
                  folders: all,
                  current: widget.folderId,
                  open: widget.openFolder,
                  rootLabel: 'Arquivo',
                ),
              ),
              if (current != null)
                IconButton(
                  tooltip: 'Editar pasta',
                  onPressed: working ? null : () => editFolder(old: current),
                  icon: const Icon(FLucideIcons.pencil, size: 18),
                ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Atualizar arquivo',
              onPressed: working ? null : widget.changed,
              icon: const Icon(FLucideIcons.refreshCw, size: 18),
            ),
            button(
              'Nova pasta',
              working ? null : () => editFolder(),
              icon: FLucideIcons.folderPlus,
            ),
            button(
              'Importar arquivo',
              working ? null : () => upload(),
              icon: FLucideIcons.upload,
              primary: true,
            ),
            button(
              'Digitalizar',
              working ? null : () => upload(scanImages: true),
              icon: FLucideIcons.scanLine,
            ),
          ],
        ),
        children: [
          FTextField(
            key: const ValueKey('archive-search'),
            focusNode: searchFocus,
            hint: 'Buscar pasta ou documento',
            control: FTextFieldControl.managed(
              controller: searchController,
              onChange: (v) {
                selection.clear();
                setState(() => search = v.text);
              },
            ),
          ),
          const SizedBox(height: 10),
          loadingLine(working),
          if (docs.isNotEmpty) tools,
          Expanded(
            child: childFolders.isEmpty && docs.isEmpty
                ? Center(
                    child: Text(
                      term.isNotEmpty
                          ? 'Nenhum resultado para esta busca.'
                          : current != null
                          ? 'Pasta vazia. Importe um arquivo ou adicione uma subpasta.'
                          : 'Nenhuma pasta ou arquivo. Crie uma pasta para importar documentos.',
                    ),
                  )
                : CustomScrollView(
                    key: PageStorageKey(widget.folderId ?? 'archive-root'),
                    slivers: [
                      SliverList.separated(
                        itemCount: childFolders.length,
                        separatorBuilder: (_, _) => const PixelDivider(),
                        itemBuilder: (_, index) =>
                            folderRow(childFolders[index]),
                      ),
                      if (widget.folderId == null && docs.isNotEmpty)
                        SliverToBoxAdapter(
                          child: sectionHeading(
                            term.isEmpty
                                ? 'Arquivos das pastas raiz'
                                : 'Documentos encontrados',
                          ),
                        ),
                      SliverList.separated(
                        itemCount: docs.length,
                        separatorBuilder: (_, _) => const PixelDivider(),
                        itemBuilder: (_, index) => documentRow(docs[index]),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
