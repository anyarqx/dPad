# dPad · Do Papel ao Digital

Aplicativo para gerenciar pastas de alunos, matrículas, horários, diários, documentos e solicitações. O cliente Flutter usa um servidor Dart com SQLite e armazenamento local de arquivos.

![Grade semanal](apps/client/assets/help/horarios.png)

## Apresentação na feira

A equipe do dPad recebeu um certificado na [VIII Feira Científica e Tecnológica da EETEPA Francisco Coimbra Lobato](https://www.even3.com.br/feira_cientifica_2026_eetepa_santarem-700616/#:~:text=DO%20PAPEL%20AO%20DIGITAL), em Santarém (PA), onde apresentou o projeto **Do Papel ao Digital: Redução do Desperdício de Papel** em 4 de dezembro de 2026.

## Abrir pela primeira vez

Os pacotes de distribuição ficam em [Releases](https://github.com/anyarqx/dPad/releases).

| Plataforma | Como abrir |
| --- | --- |
| Windows | Extraia todo o ZIP e abra `papel_digital.exe`. |
| Linux | Extraia todo o `.tar.gz` e execute `./papel_digital`. O sistema precisa de GTK 3. |
| Android | Instale o APK da arquitetura do aparelho. Informe o endereço do servidor, como `http://192.168.1.25:8080` para o APK de demonstração na rede local. Uma distribuição assinada em modo release usa HTTPS. |
| Web | Extraia o ZIP e sirva a pasta pela opção `--web` do servidor. Abra o endereço HTTP do servidor no navegador. A interface e a API compartilham a mesma origem. |

No desktop, abra **Servidor → Conexão e hospedagem**:

- Para experimentar, escolha **Este computador**, marque **Usar dados fictícios** e clique em **Hospedar nesta máquina**. Na base isolada de 1.000 alunos e 36 turmas, entre com `admin`, `secretaria`, `coordenacao`, `professor`, `gremio`, `aluno` ou `responsavel`. A senha inicial dessas contas fictícias é `dpad-demo-2026`. Use **Sair da conta** para entrar com outro usuário.
- Para iniciar uma instalação, escolha **Este computador**, mantenha a opção de dados fictícios desmarcada e hospede. A instalação começa vazia. Crie a primeira conta de administração no computador que hospeda o servidor.
- Para entrar em uma instalação que já existe, escolha **Servidor existente**, informe a URL e use a conta fornecida pela administração. **Servidor → Verificar conexão** mostra os endereços de uma instalação que está em execução.

A hospedagem normal escuta por padrão na rede local na porta 8080. Use rede controlada para testes. Para acesso público ou uso com dados institucionais, a implantação deve proteger o acesso, configurar HTTPS e manter backups da instalação.

## Primeiros cadastros

1. Cadastre o curso e a turma em **Cursos e turmas**.
2. Configure os documentos exigidos em **Modelos de pasta** e associe o modelo ao curso ou defina o padrão em **Servidor → Manutenção**. Há um [modelo editável](assets/templates/pasta-escolar.json).
3. Cadastre a pessoa em **Pastas de alunos**. A matrícula pode ser feita agora ou depois. Use **Criar acesso** no cadastro quando a pessoa precisar entrar no dPad.
4. Abra **Org. Acadêmica → Horários** para ver a grade de uma turma ativa do ano letivo mais recente. Troque a turma pelo seletor ou abra a edição pelo horário da própria turma. No diário, lance frequência e notas. O boletim mostra os registros publicados.

O **Arquivo de documentos** aceita PDF, JPEG, PNG e WebP de até 30 MB. **Digitalizar** junta imagens recortadas e ordenadas em um PDF. **Solicitações** acompanha pedidos por protocolo e **Atendimento** reúne as ações da equipe. Os guias e atalhos estão no menu **Ajuda**.

## Executar a partir do código

Use Flutter 3.47.5 e Dart 3.13, incluído no SDK Flutter. Para desktop Linux, instale clang, CMake, Ninja, pkg-config, cabeçalhos GTK 3 e liblzma.

Em um terminal, inicie o servidor:

```bash
cd apps/server
dart pub get
dart run bin/dPad_server.dart --data ../../data --host 127.0.0.1
```

Em outro terminal, abra o cliente:

```bash
cd apps/client
flutter pub get
flutter run -d linux
```

No Windows, use `-d windows`. Para a Web a partir do código, execute `flutter build web --no-web-resources-cdn` no cliente e reinicie o servidor com `--web ../client/build/web`. O endpoint `/health` identifica a instância. Use `--port` para mudar a porta e `--host 0.0.0.0` para aceitar conexões na rede. Para abrir a demonstração pelo terminal, acrescente `--test --port 8081` ao comando do servidor e conecte em `http://127.0.0.1:8081`.

## Dados e manutenção

O diretório indicado por `--data` contém `database.sqlite`, `files/` e `backups/`. Na hospedagem pelo desktop, o diretório fica em `papel-digital` dentro da pasta de suporte do aplicativo. A instância de testes usa um diretório separado com sufixo `.test`.

Em **Servidor → Manutenção**, a administração edita o nome da instituição, define o modelo de pasta padrão, cria e inspeciona backups e consulta o histórico de auditoria. A restauração guarda uma cópia da instalação anterior. Para repor a demonstração, selecione **Banco fictício incluído** na lista de backups da instância de testes.

## Verificar e empacotar

- Em `apps/server`, execute `dart analyze` e `dart test`. Em `apps/client`, execute `flutter analyze`.
- Na raiz, `python3 tools/test-client.py` executa os testes do cliente no Linux com servidor e armazenamento temporários. `python3 tools/smoke-server.py` verifica os builds do servidor e da Web com instalação, documentos, persistência, backup e restauração reais.
- O servidor pode ser compilado sozinho em `apps/server` com `dart build cli --target bin/dPad_server.dart -o build/server`. O binário fica em `build/server/bundle/bin/`.
- Os scripts em [tools/build](tools/build) montam os pacotes. A [CI](https://github.com/anyarqx/dPad/actions/workflows/release.yml) compila Linux, Windows, Android e Web. Tags `Demo-rcN` publicam uma prévia somente depois que os testes e os quatro builds terminam. O APK da prévia é de laboratório. A assinatura de distribuição é opcional nas execuções manuais.

Código sob a [licença MIT](LICENSE).
