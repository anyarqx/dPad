import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'launcher.dart';
import 'operation_status.dart';
import 'app_logo.dart';
import 'app_theme.dart';
import 'window_chrome.dart' show windowChromeEnabled;

enum SoftwareAction {
  appearance,
  connection,
  status,
  stop,
  maintenance,
  help,
  guide,
  licenses,
  activity,
  fullscreen,
  navigation,
  sidebar,
}

class SoftwareMenuObserver extends NavigatorObserver {
  Route<dynamic>? top;
  Route<dynamic>? get active =>
      top?.settings.name?.startsWith('software-menu:') == true ? top : null;
  bool get dialogOpen => top is PopupRoute && top!.isCurrent && active == null;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
  }

  bool dismissPopup() {
    final route = top;
    if (route is! ModalRoute ||
        !route.isCurrent ||
        (route is! PopupRoute && !route.willHandlePopInternally)) {
      return false;
    }
    route.navigator!.maybePop();
    return true;
  }

  bool close() {
    final route = active;
    if (route != null && route.isCurrent && route.navigator?.mounted == true) {
      route.navigator!.removeRoute(route);
      return true;
    }
    return false;
  }
}

final softwareMenuObserver = SoftwareMenuObserver();

final softwareNavigatorKey = GlobalKey<NavigatorState>();

final softwareAction = ValueNotifier<SoftwareAction?>(null);
void openSoftwareAction(SoftwareAction action) {
  if (softwareMenuObserver.dialogOpen) return;
  softwareMenuObserver.close();
  softwareAction.value = null;
  softwareAction.value = action;
}

void openActivity() => openSoftwareAction(SoftwareAction.activity);

class SoftwareMenus extends StatelessWidget {
  const SoftwareMenus({super.key});
  @override
  Widget build(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _menu('Configurações', {
        SoftwareAction.appearance: 'Aparência',
        if (windowChromeEnabled) SoftwareAction.fullscreen: 'Tela cheia',
        SoftwareAction.licenses: 'Sobre e licenças',
      }),
      _menu('Servidor', {
        SoftwareAction.connection: canHost
            ? 'Conexão e hospedagem…'
            : 'Conectar a um servidor…',
        SoftwareAction.status: 'Verificar conexão',
        SoftwareAction.maintenance: 'Manutenção',
        if (canHost) SoftwareAction.stop: 'Encerrar hospedagem local',
      }),
      _menu('Ajuda', const {
        SoftwareAction.help: 'Atalhos de teclado',
        SoftwareAction.guide: 'Guias rápidos',
      }),
      const OperationNoticeButton(onPressed: openActivity),
    ],
  );
  Widget _menu(String label, Map<SoftwareAction, String> items) => Builder(
    builder: (c) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(c).colorScheme.onSurface,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: () async {
        if (softwareMenuObserver.dialogOpen) return;
        final target = softwareNavigatorKey.currentContext ?? c;
        final navigator = Navigator.of(target, rootNavigator: true);
        final same =
            softwareMenuObserver.active?.settings.name ==
            'software-menu:$label';
        softwareMenuObserver.close();
        if (same) return;
        final overlay =
            navigator.overlay!.context.findRenderObject()! as RenderBox;
        final button = c.findRenderObject()! as RenderBox;
        final origin =
            button.localToGlobal(Offset(0, button.size.height)) -
            overlay.localToGlobal(Offset.zero);
        final action = await showMenu<SoftwareAction>(
          context: target,
          requestFocus: true,
          routeSettings: RouteSettings(name: 'software-menu:$label'),
          constraints: BoxConstraints(
            minWidth: 140,
            maxWidth: MediaQuery.textScalerOf(c).scale(224).clamp(224, 340),
          ),
          menuPadding: const EdgeInsets.symmetric(vertical: 4),
          position: RelativeRect.fromRect(
            origin & Size(button.size.width, 0),
            Offset.zero & overlay.size,
          ),
          items: [
            for (final entry in items.entries)
              PopupMenuItem(
                value: entry.key,
                height: 38,
                enabled: entry.key != SoftwareAction.stop || isHosting,
                child: Text(entry.value),
              ),
          ],
        );
        if (action != null) openSoftwareAction(action);
      },
      child: Text(label, style: const TextStyle(fontSize: 13)),
    ),
  );
}

Future<void> showShortcutTable(
  BuildContext context, {
  required bool desktop,
}) => showDialog<void>(
  context: context,
  builder: (c) {
    final scheme = Theme.of(c).colorScheme;
    final groups = {
      'Aplicativo': [
        ('F1', 'Abrir a tabela de atalhos'),
        ('Shift + F1', 'Abrir os guias rápidos'),
        if (desktop) ('F11', 'Entrar ou sair da tela cheia'),
        ('Ctrl + Alt + K', 'Ir para uma seção'),
        ('Ctrl + Alt + B', 'Recolher ou abrir a navegação'),
      ],
      'Listas e arquivo': [
        ('Ctrl / ⌘ + clique', 'Alternar a seleção de um item'),
        ('Shift + clique', 'Selecionar um intervalo de itens'),
        ('Ctrl / ⌘ + A', 'Selecionar os itens visíveis'),
        ('Esc', 'Fechar o menu aberto ou limpar a seleção'),
        ('Delete', 'Excluir documentos selecionados, com confirmação'),
        ('F2', 'Editar o documento selecionado no arquivo'),
        ('Alt + ↑', 'Subir uma pasta no arquivo'),
        ('Ctrl / ⌘ + F', 'Buscar no arquivo'),
      ],
      'Formulários e tabelas': [
        ('Tab / Shift + Tab', 'Avançar ou voltar entre campos e controles'),
        ('Enter', 'Confirmar um resultado único no seletor'),
        ('Espaço', 'Marcar ou desmarcar a caixa em foco'),
      ],
    };
    Widget cell(String value, {bool heading = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text(
        value,
        style: TextStyle(
          fontSize: 13,
          fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Atalhos de teclado'),
      content: SizedBox(
        width: 570,
        child: SingleChildScrollView(
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(2)},
            border: TableBorder(
              horizontalInside: BorderSide(color: scheme.outlineVariant),
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: scheme.surfaceContainer),
                children: [
                  cell('Tecla', heading: true),
                  cell('Ação', heading: true),
                ],
              ),
              for (final group in groups.entries) ...[
                TableRow(
                  decoration: BoxDecoration(color: scheme.surfaceContainerLow),
                  children: [
                    cell(group.key, heading: true),
                    const SizedBox.shrink(),
                  ],
                ),
                for (final row in group.value)
                  TableRow(children: [cell(row.$1), cell(row.$2)]),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Fechar'),
        ),
      ],
    );
  },
);

Future<void> showQuickGuides(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.maybePop(c),
    },
    child: AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Guias rápidos'),
      content: SizedBox(
        width: 630,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (asset, title, instruction) in const [
              (
                'pasta-aluno',
                'Conferir documentos',
                'Abra a pasta do aluno e selecione Documentos. Clique no item para abrir o arquivo ou adicionar o que falta.',
              ),
              (
                'horarios',
                'Montar o horário',
                'Em Org. Acadêmica, abra Horários, escolha a turma e selecione a célula do dia e período.',
              ),
              (
                'atendimento',
                'Atender uma solicitação',
                'Abra o pedido pelo assunto. No painel de detalhes, inicie o atendimento, responda ou conclua.',
              ),
              (
                'arquivo',
                'Navegar no arquivo',
                'Clique na pasta para abrir. Use o caminho no topo para voltar a qualquer nível.',
              ),
            ])
              ExpansionTile(
                title: Text(title),
                childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(instruction),
                  const SizedBox(height: 8),
                  Tooltip(
                    message: 'Ampliar captura',
                    child: InkWell(
                      onTap: () => showDialog<void>(
                        context: c,
                        builder: (_) => Dialog(
                          child: InteractiveViewer(
                            maxScale: 4,
                            child: Image.asset(
                              'assets/help/$asset.png',
                              semanticLabel: title,
                            ),
                          ),
                        ),
                      ),
                      child: AspectRatio(
                        aspectRatio: 1.6,
                        child: Image.asset(
                          'assets/help/$asset.png',
                          semanticLabel: title,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(c),
          child: const Text('Fechar'),
        ),
      ],
    ),
  ),
);

class SoftwareToolbar extends StatelessWidget {
  const SoftwareToolbar({super.key});
  @override
  Widget build(BuildContext c) => Material(
    color: AppSurfaces.of(c).chrome,
    child: const SizedBox(
      height: 44,
      child: Row(
        children: [
          SizedBox(width: 16),
          AppLogo(size: 22),
          SizedBox(width: 10),
          Text(
            'dPad',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          SizedBox(width: 24),
          SoftwareMenus(),
        ],
      ),
    ),
  );
}
