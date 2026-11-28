import 'package:material_ui/material_ui.dart';

import '../../shared/api.dart';
import '../../shared/app_logo.dart';
import '../../shared/widgets.dart';

class AuthPage extends StatefulWidget {
  final Api api;
  final JsonMap status;
  final VoidCallback authenticated, connection;
  final String? message;
  const AuthPage({
    super.key,
    required this.api,
    required this.status,
    required this.authenticated,
    required this.connection,
    this.message,
  });
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final name = TextEditingController(),
      login = TextEditingController(),
      password = TextEditingController(),
      confirmation = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final c in [name, login, password, confirmation]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final setup = widget.status['setupRequired'] == true;
    if (login.text.trim().isEmpty ||
        password.text.isEmpty ||
        (setup && name.text.trim().isEmpty)) {
      setState(() => error = 'Preencha os campos para continuar.');
      return;
    }
    if (setup && (password.text.length < 12 || password.text.length > 128)) {
      setState(() => error = 'A senha deve ter entre 12 e 128 caracteres.');
      return;
    }
    if (setup && password.text != confirmation.text) {
      setState(() => error = 'As senhas precisam ser iguais.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.authenticate({
        'name': name.text,
        'login': login.text,
        'password': password.text,
      }, setup: setup);
      if (mounted) widget.authenticated();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = widget.status['setupRequired'] == true;
    final remoteSetup = setup && widget.status['setupLocal'] != true;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: AppLogo(size: 52),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    setup ? 'Configurar a instalação' : 'Entrar no dPad',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    remoteSetup
                        ? 'O administrador precisa configurar a instalação no computador do servidor antes do primeiro acesso.'
                        : setup
                        ? 'Crie a primeira conta administrativa. A senha deve ter de 12 a 128 caracteres.'
                        : 'Use a conta cadastrada pela administração.',
                    style: const TextStyle(fontSize: 13, height: 1.6),
                  ),
                  const SizedBox(height: 24),
                  if (!remoteSetup) ...[
                    if (setup)
                      field('Nome do administrador', name, enabled: !busy),
                    field(
                      'Usuário',
                      login,
                      enabled: !busy,
                      autofillHints: const [AutofillHints.username],
                    ),
                    field(
                      'Senha',
                      password,
                      obscure: true,
                      enabled: !busy,
                      tip: setup ? 'Use de 12 a 128 caracteres.' : null,
                      autofillHints: [
                        setup
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      onSubmitted: setup ? null : (_) => submit(),
                    ),
                    if (setup)
                      field(
                        'Confirmar senha',
                        confirmation,
                        obscure: true,
                        enabled: !busy,
                        onSubmitted: (_) => submit(),
                      ),
                    if (error != null || widget.message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          error ?? widget.message!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                    button(
                      setup ? 'Criar administrador' : 'Entrar',
                      busy ? null : submit,
                      primary: true,
                      loading: busy,
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: busy ? null : widget.connection,
                    child: const Text('Alterar conexão'),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.api.base,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).hintColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
