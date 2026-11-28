part of 'workspace.dart';

extension _Dialogs on _WorkspaceState {
  Future<void> documentForm(JsonMap data, JsonMap d) async {
    final name = TextEditingController(text: d['name']);
    final type = TextEditingController(text: d['type']);
    final note = TextEditingController(text: d['note']);
    String folder = d['folder'], status = d['status'];
    final folders = List<JsonMap>.from(data['folders']);
    final oldArea = folders.firstWhere((f) => f['id'] == folder)['area'];
    final owner = List<JsonMap>.from(data['students'])
        .where((p) => p['folder'] == folder)
        .firstOrNull;
    final documentTypes = <String>{d['type']};
    if (owner == null) {
      for (final template in List<JsonMap>.from(data['templates'])) {
        documentTypes.addAll(List<String>.from(template['documents']));
      }
    } else {
      try {
        final person = await api.get('students/${owner['id']}');
        documentTypes.addAll([
          for (final item in person['requirements']) item['type'] as String,
        ]);
      } catch (e) {
        if (mounted) feedbackError(context, e);
      }
    }
    if (!mounted) {
      name.dispose();
      type.dispose();
      note.dispose();
      return;
    }
    bool saving = false;
    final staff =
        data['session']['user']['department'] != null ||
        data['session']['user']['role'] == 'admin';
    await showEditorDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Editar documento'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  field('Nome', name),
                  SuggestionField(
                    label: 'Tipo documental',
                    controller: type,
                    suggestions: documentTypes.toList(),
                  ),
                  selector(
                    'Pasta',
                    folder,
                    folders
                        .where(
                          (f) =>
                              f['area'] == oldArea ||
                              data['session']['user']['role'] == 'admin' ||
                              data['session']['user']['department'] ==
                                  'secretaria',
                        )
                        .map(
                          (f) => DropdownMenuItem(
                            value: f['id'] as String,
                            child: Text(pathOf(f['id'], folders)),
                          ),
                        )
                        .toList(),
                    (v) => set(() => folder = v!),
                  ),
                  if (staff)
                    selector(
                      'Conferência',
                      status,
                      [
                            'Aguardando conferência',
                            'Conferido',
                            'Precisa de correção',
                          ]
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      (v) => set(() => status = v!),
                    ),
                  field('Observação', note, lines: 2),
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
              'Salvar',
              saving
                  ? null
                  : () async {
                      set(() => saving = true);
                      try {
                        final r = await api.send(
                          'PATCH',
                          'documents/${d['id']}',
                          {
                            'revision': d['revision'],
                            'name': name.text,
                            'type': type.text,
                            'folder': folder,
                            'status': status,
                            'note': note.text,
                          },
                        );
                        stateChange(() => selected = r);
                        refresh();
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        if (c.mounted) feedbackError(c, e);
                      } finally {
                        if (c.mounted) set(() => saving = false);
                      }
                    },
              primary: true,
            ),
          ],
        ),
      ),
    );
    name.dispose();
    type.dispose();
    note.dispose();
  }

  Future<void> requestAction(JsonMap r, String action, String title) async {
    final text = TextEditingController();
    String department = r['department'] == 'secretaria'
        ? 'coordenacao'
        : 'secretaria';
    bool saving = false;
    await showEditorDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (action == 'forward')
                  selector(
                    'Setor',
                    department,
                    ['secretaria', 'coordenacao']
                        .where((d) => d != r['department'])
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    (v) => department = v!,
                  ),
                field('Mensagem', text, lines: 4),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            button(
              'Confirmar',
              saving
                  ? null
                  : () async {
                      set(() => saving = true);
                      try {
                        await api.send('POST', 'requests/${r['id']}/actions', {
                          'revision': r['revision'],
                          'action': action,
                          'text': text.text,
                          'department': department,
                        });
                        if (action == 'forward') {
                          stateChange(() => selected = null);
                        } else {
                          await choose(r, 'request');
                        }
                        refresh();
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        if (c.mounted) feedbackError(c, e);
                      } finally {
                        if (c.mounted) set(() => saving = false);
                      }
                    },
              primary: true,
            ),
          ],
        ),
      ),
    );
    text.dispose();
  }

  Future<void> attachForm(JsonMap data, JsonMap r) async {
    final already = (r['documents'] as List? ?? []).map((d) => d['id']).toSet();
    final docs = List<JsonMap>.from(data['documents'])
        .where((d) => !already.contains(d['id']))
        .toList();
    final ids = await pickMany(
      context,
      title: 'Associar documentos',
      choices: [
        for (final d in docs)
          SearchChoice(d['id'], d['name'], description: d['type']),
      ],
    );
    if (ids == null || ids.isEmpty || !mounted) return;
    await run(() async {
      await api.send('POST', 'bulk', {
        'resource': 'documents',
        'action': 'attach',
        'items': [
          for (final d in docs.where((d) => ids.contains(d['id'])))
            {'id': d['id'], 'revision': d['revision']},
        ],
        'fields': {'request': r['id']},
      });
      await choose(r, 'request');
    });
  }

  Future<void> connectHosted(String value, {required bool testMode}) async {
    final port = int.tryParse(value.trim());
    if (port == null || port < 1 || port > 65535) {
      throw const FormatException('Informe uma porta entre 1 e 65535.');
    }
    final local = await host(port: port, testMode: testMode);
    await connect(local.toString());
    await preferences.setInt(testMode ? 'demoPort' : 'hostPort', local.port);
  }

  Future<void> connect(String value) async {
    final previous = api.base;
    await api.health(value);
    await preferences.setString('api', api.base);
    if (previous != api.base) await preferences.remove('profile');
    if (!mounted) return;
    if (previous != api.base) {
      drafts.clear();
      go('students');
    }
    refresh();
  }

  Future<void> connection({bool hostHere = false}) async {
    if (connectionOpen) return;
    connectionOpen = true;
    const existing = 'Servidor existente', local = 'Este computador';
    final address = TextEditingController(text: api.base);
    final port = TextEditingController();
    bool testMode = false, testing = false;
    String? error;
    String section = canHost && hostHere ? local : existing;
    void updatePort() => port.text =
        (preferences.getInt(testMode ? 'demoPort' : 'hostPort') ??
                (testMode ? 8081 : 8080))
            .toString();
    updatePort();
    try {
      await showEditorDialog<void>(
        barrierDismissible: false,
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (c, set) {
            final hosting = section == local;
            Future<void> submit() async {
              if (testing) return;
              set(() {
                testing = true;
                error = null;
              });
              try {
                if (hosting) {
                  await connectHosted(port.text, testMode: testMode);
                } else {
                  await connect(address.text);
                }
                if (c.mounted) Navigator.pop(c);
              } catch (e) {
                if (c.mounted) set(() => error = e.toString());
              } finally {
                if (c.mounted) set(() => testing = false);
              }
            }

            return PopScope(
              canPop: !testing,
              child: AlertDialog(
                title: const Text('Conexão e hospedagem'),
                content: SizedBox(
                  width: 400,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (canHost) ...[
                          IgnorePointer(
                            ignoring: testing,
                            child: SectionTabs(
                              items: const [existing, local],
                              value: section,
                              onChanged: (value) => set(() {
                                section = value;
                                error = null;
                              }),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (hosting) ...[
                          field(
                            'Porta local',
                            port,
                            kind: FieldKind.integer,
                            enabled: !testing,
                            onSubmitted: (_) => submit(),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Usar dados fictícios'),
                            subtitle: const Text(
                              'Abre uma instalação separada, acessível neste computador.',
                            ),
                            value: testMode,
                            onChanged: testing
                                ? null
                                : (value) => set(() {
                                    testMode = value ?? false;
                                    error = null;
                                    updatePort();
                                  }),
                          ),
                        ] else
                          field(
                            'Endereço do servidor',
                            address,
                            hint: 'https://instituicao.exemplo.br',
                            keyboardType: TextInputType.url,
                            enabled: !testing,
                            onSubmitted: (_) => submit(),
                          ),
                        if (error != null)
                          Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(c).colorScheme.error,
                            ),
                            semanticsLabel: 'Falha na conexão. ${error!}',
                          ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: testing ? null : () => Navigator.pop(c),
                    child: const Text('Fechar'),
                  ),
                  button(
                    hosting ? 'Hospedar nesta máquina' : 'Testar e conectar',
                    submit,
                    primary: true,
                    loading: testing,
                  ),
                ],
              ),
            );
          },
        ),
      );
    } finally {
      connectionOpen = false;
      address.dispose();
      port.dispose();
    }
  }

  Future<void> settings() async {
    await showEditorDialog(
      context: context,
      builder: (_) => ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (c, mode, _) {
          final dark =
              mode == ThemeMode.dark ||
              (mode == ThemeMode.system &&
                  MediaQuery.platformBrightnessOf(c) == Brightness.dark);
          final tokens = appTheme(
            dark: dark,
            touch: MediaQuery.sizeOf(c).width < 600,
          );
          return Theme(
            data: materialTheme(tokens, dark: dark),
            child: FTheme(
              data: tokens,
              child: Builder(
                builder: (c) => AlertDialog(
                  title: const Text('Configurações'),
                  content: SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          selector(
                            'Tema',
                            mode.name,
                            const [
                              DropdownMenuItem(
                                value: 'system',
                                child: Text('Sistema'),
                              ),
                              DropdownMenuItem(
                                value: 'light',
                                child: Text('Claro'),
                              ),
                              DropdownMenuItem(
                                value: 'dark',
                                child: Text('Escuro'),
                              ),
                            ],
                            (v) async {
                              themeMode.value = ThemeMode.values.firstWhere(
                                (m) => m.name == v,
                              );
                              await preferences.setInt(
                                'theme',
                                themeMode.value.index,
                              );
                            },
                          ),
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
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> showServerStatus() async {
    String result;
    JsonMap info = {};
    try {
      info = await api.checkServer(api.base);
      result = 'Servidor disponível';
    } catch (e) {
      result = e.toString();
    }
    if (!mounted) return;
    await showEditorDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Servidor'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result),
                const SizedBox(height: 12),
                SelectableText(api.base),
                if (info['listen'] != null) ...[
                  const SizedBox(height: 12),
                  Text('Escuta: ${info['listen']}'),
                  const SizedBox(height: 8),
                  for (final address in List<String>.from(
                    info['addresses'] ?? [],
                  ))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SelectableText(address),
                    ),
                ],
                const SizedBox(height: 12),
                Text(
                  isHosting
                      ? 'Hospedagem controlada: $hostedAddress. Esta conexão pode apontar para outro servidor.'
                      : 'Conexão a uma instalação existente.',
                ),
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
      ),
    );
  }

  Future<void> stopHosting() async {
    if (!isHosting ||
        !await confirm(
          context,
          'Encerrar o servidor hospedado por este aplicativo?',
        )) {
      return;
    }
    await run(() async {
      final connected = api.base == hostedAddress?.origin;
      await stopHost();
      if (!mounted) return;
      if (connected) {
        api
          ..token = null
          ..profile = 'local';
        await preferences.remove('profile');
        if (!mounted) return;
        drafts.clear();
        go('students');
      }
      if (mounted) feedback(context, 'Hospedagem encerrada.');
    });
  }

  Future<void> changePassword() async {
    final old = TextEditingController(),
        password = TextEditingController(),
        confirmation = TextEditingController();
    bool busy = false;
    String? error;
    final changed = await showEditorDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Alterar minha senha'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  field('Senha atual', old, obscure: true, enabled: !busy),
                  field(
                    'Nova senha',
                    password,
                    obscure: true,
                    enabled: !busy,
                    tip: 'Use de 12 a 128 caracteres.',
                  ),
                  field(
                    'Confirmar nova senha',
                    confirmation,
                    obscure: true,
                    enabled: !busy,
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        error!,
                        style: TextStyle(color: Theme.of(c).colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c, false),
              child: const Text('Cancelar'),
            ),
            button(
              'Alterar e entrar novamente',
              busy
                  ? null
                  : () async {
                      if (password.text.length < 12 ||
                          password.text != confirmation.text) {
                        set(
                          () => error = 'Use ao menos 12 caracteres e confirme a mesma senha.',
                        );
                        return;
                      }
                      set(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await api.send('POST', 'auth/password', {
                          'oldPassword': old.text,
                          'newPassword': password.text,
                        });
                        if (c.mounted) Navigator.pop(c, true);
                      } catch (e) {
                        if (c.mounted) set(() => error = '$e');
                      } finally {
                        if (c.mounted) set(() => busy = false);
                      }
                    },
              primary: true,
              loading: busy,
            ),
          ],
        ),
      ),
    );
    for (final controller in [old, password, confirmation]) {
      controller.dispose();
    }
    if (changed == true && mounted) {
      api.token = null;
      drafts.clear();
      go('students');
      refresh();
    }
  }

  Future<void> reviewForm(JsonMap d) async {
    var status = d['status'] as String;
    final note = TextEditingController(text: d['note']);
    await showEditorDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Conferência documental'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                selector(
                  'Situação',
                  status,
                  ['Aguardando conferência', 'Conferido', 'Precisa de correção']
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  (v) => set(() => status = v!),
                ),
                field('Observação', note, lines: 2),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            button('Salvar', () async {
              try {
                final updated = await api.send(
                  'POST',
                  'documents/${d['id']}/review',
                  {
                    'revision': d['revision'],
                    'status': status,
                    'note': note.text,
                  },
                );
                stateChange(() => selected = updated);
                refresh();
                if (c.mounted) Navigator.pop(c);
              } catch (e) {
                if (c.mounted) feedbackError(c, e);
              }
            }, primary: true),
          ],
        ),
      ),
    );
    note.dispose();
  }
}
