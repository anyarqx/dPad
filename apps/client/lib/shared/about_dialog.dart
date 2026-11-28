import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_logo.dart';
import 'editor_page.dart';

Future<void> showAboutAndLicenses(BuildContext context) async {
  final license = rootBundle.loadString('assets/LICENSE');
  final dependencies = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Row(
        children: [
          AppLogo(size: 28),
          SizedBox(width: 12),
          Text('Sobre o dPad'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: FutureBuilder(
            future: license,
            builder: (c, state) => state.hasError
                ? const Text('Não foi possível ler o arquivo LICENSE.')
                : state.hasData
                ? SelectableText(state.data!.trim())
                : const LinearProgressIndicator(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Licenças de dependências'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
  if (dependencies == true && context.mounted) {
    await openEditor<void>(context, const LicensePage(applicationName: 'dPad'));
  }
}
