# Fila de Atendimento

Aplicativo móvel para gerenciamento de filas de atendimento em um único estabelecimento, desenvolvido como projeto acadêmico da Universidade Federal da Bahia (UFBA).

O objetivo é oferecer uma solução simples para clientes entrarem em uma fila sem necessidade de cadastro obrigatório e acompanharem seu atendimento, enquanto o estabelecimento gerencia a fila e controla o andamento dos serviços.

## Status do projeto

**Em desenvolvimento — integração do fluxo do cliente e da operação dos atendentes com a API REST.**

O cliente pode consultar filas ativas, entrar em uma fila sem criar conta,
acompanhar a senha e a posição retornadas pelo backend e cancelar uma senha
ainda aguardando. Quando o atendimento termina (concluído ou ausência), o botão
"Pegar nova senha" libera a credencial e volta à lista de filas. O estado
reativo é gerenciado com Flutter Signals.

Atendentes autenticados podem consultar filas ativas e inativas, selecionar uma
fila ativa e visualizar os tickets do dia. No cartão
"Atendimento atual", o atendente chama o próximo cliente, inicia e finaliza o
atendimento ou registra a ausência do cliente chamado. Finalização e ausência
exigem confirmação. Conflitos retornados pelo backend, como outro ticket já
chamado na fila, são exibidos e a lista de tickets é recarregada.

Com um cliente chamado ou em atendimento, o atendente cadastra ou substitui o
link do Google Meet pelo botão "Cadastrar link". O aplicativo valida o formato
antes de enviar, com a mesma regra do backend. O link cadastrado volta na lista
de tickets do atendente, inclusive após um novo login ou quando outro atendente
o cadastra.

As telas são atualizadas automaticamente a cada 10 segundos: o cliente acompanha
a situação da senha (e recebe o link da reunião) e, sem senha, a lista de filas;
o atendente acompanha os tickets da fila selecionada. A atualização automática
não exibe indicador de carregamento, é suspensa com o aplicativo em segundo
plano e retomada imediatamente ao voltar, e descarta respostas que chegam depois
de uma ação do usuário, para não exibir dados antigos. O botão "Atualizar"
continua disponível. A atualização em tempo real por WebSocket, prevista no MVP,
ainda não foi implementada; até lá, a sincronização é feita por consultas
periódicas à API REST.

Administradores têm acesso à "Área do administrador", exibida somente para o
papel `ADMIN`. Nela, a tela "Atendentes" lista a equipe e permite cadastrar
atendentes (sempre com o papel `ATTENDANT`), editar nome e e-mail e ativar ou
desativar funcionários. A desativação exige confirmação, e a própria conta não
pode ser desativada pelo aplicativo. O administrador também redefine a senha de
outro funcionário ("Redefinir senha"), definindo uma senha provisória que deve
ser informada pessoalmente; as sessões abertas desse funcionário são
encerradas. A tela "Filas" lista filas ativas e
inativas e permite criar, editar nome e descrição, ativar ou desativar (com
confirmação) e excluir filas; o backend recusa a exclusão de filas que já
possuem tickets, e o aplicativo orienta a desativá-las. No backend, criar,
editar e excluir filas exige sessão de `ADMIN`; a consulta de filas continua
pública, pois o cliente escolhe a fila sem login.

O token privado do ticket é guardado com `flutter_secure_storage`, enviado
somente no cabeçalho Bearer e removido após cancelamento confirmado, rejeição
da credencial pela API ou quando o cliente pega uma nova senha depois de
encerrado o atendimento. Na inicialização, o aplicativo tenta restaurar o ticket
salvo. Quando o atendente cadastra o link de reunião, o cliente pode abri-lo
pelo aplicativo; a criação da reunião no Google Meet continua manual.

## Objetivos do MVP

Desenvolver uma aplicação que permita:

- Organizar a fila de atendimento de um estabelecimento.
- Permitir que clientes ingressem na fila sem cadastro obrigatório.
- Gerar senhas sequenciais diariamente.
- Permitir o acompanhamento da posição e do status do atendimento.
- Disponibilizar ferramentas de gerenciamento para atendentes e administradores.
- Manter os dados centralizados para compartilhamento entre diferentes dispositivos.
- Atualizar as informações da fila para os participantes por meio de comunicação em tempo real.

## Funcionalidades do MVP

### Para clientes

- Entrar na fila quando ela estiver aberta.
- Informar o nome ou identificador necessário para o atendimento.
- Receber uma senha sequencial.
- Receber um mecanismo de acesso privado para acompanhar seu atendimento.
- Consultar a posição na fila.
- Acompanhar o status do atendimento.
- Cancelar sua participação enquanto ainda estiver aguardando.
- Visualizar o status e abrir o link de reunião disponibilizado pelo atendente.

Não será obrigatório criar uma conta para participar da fila.

### Para atendentes

- Visualizar os clientes que aguardam atendimento.
- Consultar a situação atual da fila.
- Chamar o próximo cliente, respeitando a ordem de entrada.
- Iniciar um atendimento.
- Finalizar um atendimento.
- Registrar a ausência de um cliente chamado.
- Consultar informações básicas dos atendimentos do dia.

Os atendentes deverão estar autenticados e vinculados ao estabelecimento.

### Para administradores

- Configurar as informações do estabelecimento.
- Abrir, pausar e fechar a fila.
- Gerenciar os atendentes.
- Consultar o histórico básico de atendimentos.
- Executar as operações disponíveis aos atendentes.

O administrador também poderá atuar como atendente.

## Regras de negócio definidas para o MVP

As seguintes regras orientam a implementação do sistema.

### Funcionamento da fila

- O MVP contempla um único estabelecimento e uma fila inicial.
- A entrada de novos clientes somente será permitida quando a fila estiver aberta.
- A ordem de atendimento seguirá o princípio FIFO (*First In, First Out*), respeitando a ordem de entrada.
- As senhas serão sequenciais e reiniciadas diariamente.
- A posição do cliente será calculada a partir da situação atual da fila, não sendo armazenada como informação fixa.
- A fila poderá assumir os estados `OPEN`, `PAUSED` e `CLOSED`.

### Estados dos atendimentos

Cada atendimento poderá assumir um dos seguintes estados:

| Estado | Descrição |
|---|---|
| `WAITING` | Cliente aguardando atendimento |
| `CALLED` | Cliente chamado pelo atendente |
| `IN_SERVICE` | Atendimento em andamento |
| `COMPLETED` | Atendimento finalizado |
| `CANCELLED` | Participação cancelada pelo cliente enquanto aguardava |
| `NO_SHOW` | Cliente não compareceu após ser chamado |

### Controle dos atendimentos

- Somente um atendimento poderá estar chamado ou em execução por vez em uma mesma fila e data.
- O cliente somente poderá cancelar sua participação enquanto estiver aguardando.
- A ausência será registrada quando o cliente não comparecer após ser chamado.
- As operações de alteração de estado deverão respeitar as regras de negócio.
- O backend será responsável por controlar concorrência, consistência e integridade das operações.
- Os eventos importantes dos atendimentos deverão ser registrados para permitir a consulta do histórico.

### Segurança e acesso

- Clientes não precisarão criar contas para entrar na fila.
- O acompanhamento individual será realizado por meio de um token secreto aleatório.
- O backend armazenará o hash do token, e não seu valor original.
- Atendentes e administradores deverão utilizar autenticação.
- As permissões de acesso serão verificadas pelo backend.

## Escopo do MVP

O primeiro estágio do produto será limitado a:

- Um único estabelecimento.
- Uma fila inicial.
- Clientes sem cadastro obrigatório.
- Atendentes e administradores autenticados.
- Aplicativo móvel com desenvolvimento inicial voltado para Android.
- Arquitetura preparada para futura compatibilidade com iOS.
- Dados centralizados em PostgreSQL.
- Comunicação entre frontend e backend por API REST.
- Atualizações da fila em tempo real por WebSocket.

### Funcionalidades fora do MVP

Não fazem parte da primeira versão:

- Agendamento de atendimentos.
- Pagamentos.
- Múltiplos estabelecimentos ou filiais.
- Múltiplas filas simultâneas.
- Inteligência artificial.
- Relatórios avançados.
- Notificações push.
- Integração com WhatsApp.

Essas funcionalidades poderão ser avaliadas em versões futuras.

## Tecnologias

### Aplicação atual

| Tecnologia | Finalidade |
|---|---|
| Flutter 3.24.3 | Desenvolvimento da aplicação |
| Dart SDK `^3.5.3` | Linguagem de programação |
| Material 3 | Componentes e identidade visual |
| `cupertino_icons` | Ícones |
| `flutter_test` | Testes automatizados |
| `flutter_lints` | Análise estática e boas práticas |
| `signals` | Gerenciamento reativo de estado |
| `signals_flutter` | Integração dos Signals com widgets Flutter |

Tema Material 3 com esquema de cores baseado na cor índigo.

### Identidade visual

A identidade oficial do produto é **Atendimento Smart**, com o slogan “Filas organizadas. Atendimento eficiente.” A marca representa três pessoas conectadas por uma curva, simbolizando organização e fluxo de atendimento.

Paleta institucional:
- Petróleo: `#023047`
- Turquesa: `#06B6D4`
- Cinza-azulado: `#64748B`
- Branco quente: `#F8FAFC`

A tipografia preferencial é **Inter**, com Roboto ou sans-serif do sistema como alternativas.

![Logomarca horizontal do Atendimento Smart](assets/brand/logo-horizontal.svg)

- [Manual de identidade visual](docs/identidade-visual/MANUAL_IDENTIDADE_VISUAL.md)
- [Logomarca horizontal (SVG)](assets/brand/logo-horizontal.svg)
- [Logomarca vertical (SVG)](assets/brand/logo-vertical.svg)
- [Ícone do aplicativo (SVG)](assets/brand/app-icon.svg)
- [Ícone do aplicativo (PNG, 512 × 512)](assets/brand/app-icon-512.png)
- [Prancha de referência (SVG)](assets/brand/brand-board.svg)
- [Prancha de referência (PNG)](assets/brand/brand-board.png)

Os tokens e o tema Flutter de referência estão em `lib/theme/atendimento_smart_theme.dart`. Eles ainda não foram aplicados globalmente; a interface atual mantém o esquema índigo existente. O ícone PNG foi preparado em 512 × 512 a partir do arquivo fornecido.

Signals gerencia o estado reativo das filas, do ticket e das operações; os dados
são obtidos da API REST. As consultas ao backend são manuais nesta etapa; não há
polling nem WebSocket no fluxo do cliente.

A infraestrutura do backend, PostgreSQL e API REST está implementada. O CRUD de filas,
gerenciamento de tickets, autenticação e operações dos atendentes estão disponíveis.
WebSocket e integração com a API do Google Meet ainda não fazem parte desta etapa.

### Backend local

O backend fica isolado em `backend/` e utiliza Node.js, TypeScript, Fastify e o cliente
PostgreSQL `pg`. O fluxo Flutter consome as rotas REST existentes sem alterar o backend.

Pré-requisitos: Node.js 22 ou superior, npm, Docker e Docker Compose. Versões
anteriores não executam `npm test`, pois o padrão `test/**/*.test.ts` depende do
suporte a globs do executor de testes do Node.js.

Para configurar e iniciar o ambiente local:

```bash
cp .env.example backend/.env
docker compose up -d postgres
cd backend
npm install
npm run dev
```

Em desenvolvimento, o backend aceita CORS somente de origens HTTP em
`localhost` ou `127.0.0.1`, incluindo a porta dinâmica usada pelo Flutter Web.
Em produção, defina `NODE_ENV=production` e configure `CORS_ALLOWED_ORIGINS`
como uma lista separada por vírgulas de origens completas, sem caminhos ou barra
final, por exemplo `https://app.example.com,https://admin.example.com`. Se a
variável estiver ausente em produção, nenhuma origem de navegador será permitida.

O arquivo `backend/.env` é local e ignorado pelo Git. O PostgreSQL utiliza o volume
Docker `fila_atendimento_postgres_data`. As migrações criam `schema_migrations`, `queues`,
`tickets`, `attendants` e `attendant_sessions`. Senhas são armazenadas com scrypt; tokens
de sessão e de acompanhamento são persistidos somente como hashes SHA-256.

Scripts principais do backend:

```bash
npm test
npm run test:integration
npm run admin:create
npm run admin:reset-password
npm run lint
npm run typecheck
npm run build
npm start
```

O teste de integração usa exclusivamente `TEST_DATABASE_URL` e não faz fallback
para `DATABASE_URL`. Crie previamente um banco isolado com nome terminado em
`_test` (por exemplo, `fila_atendimento_test`) e configure a variável localmente:

```bash
export TEST_DATABASE_URL=postgresql://<usuario>:<senha>@localhost:5432/fila_atendimento_test
cd backend
npm run test:integration
```

Sem `TEST_DATABASE_URL`, os testes de integração são ignorados com uma justificativa
explícita. Eles removem somente os registros criados por cada teste e nunca executam
`DROP DATABASE`, `DROP SCHEMA` ou limpeza global de dados preexistentes.

### Autenticação e operação dos atendentes

Funcionários autenticam-se com `POST /auth/login` e enviam a sessão opaca em
`Authorization: Bearer <session_token>`. A sessão expira após 12 horas.
`POST /auth/logout` a revoga e pode ser repetido; `GET /auth/me` retorna o funcionário
autenticado. Tokens de sessão são independentes dos tokens de cliente usados em
`/tickets/me`.

Há dois papéis: `ADMIN` e `ATTENDANT`. Ambos podem consultar e operar filas; somente
`ADMIN` pode criar, editar e excluir filas e listar, criar e atualizar atendentes. O endpoint de criação aceita
somente o papel `ATTENDANT`; alterações cadastrais não permitem mudar papéis.

O primeiro administrador é criado manualmente depois de iniciar o PostgreSQL e
instalar as dependências. Execute dentro de `backend/`:

```bash
npm run admin:create
```

O script usa `DATABASE_URL` da configuração local, solicita nome, e-mail, senha e
confirmação; a digitação da senha não é exibida. Ele aplica as migrações pendentes,
valida os dados e recusa a criação se já existir qualquer administrador. A checagem
e inserção são serializadas no banco para impedir criação duplicada concorrente.
Não há endpoint público nem bootstrap automático. O script encerra o pool mesmo
em caso de falha e não exibe senha ou hash.

Qualquer funcionário troca a própria senha pelo botão "Alterar minha senha", na
área do atendente, informando a senha atual (`POST /auth/password`). A nova senha
segue a mesma regra do cadastro (12 a 128 caracteres) e deve ser diferente da
atual. A sessão usada na troca continua ativa e as demais sessões do funcionário
são encerradas. Senha atual incorreta responde `400`, e não `401`, para não
encerrar a sessão.

Quem esqueceu a senha pede ao administrador que a redefina
(`PUT /attendants/:id/password`), o que encerra todas as sessões desse
funcionário. O administrador não redefine a própria senha por essa rota. Se
nenhum administrador conseguir entrar, a senha de um administrador pode ser
redefinida pelo terminal do servidor, dentro de `backend/`:

```bash
npm run admin:reset-password
```

O script solicita o e-mail de um administrador, a nova senha e a confirmação,
sem exibir a senha, e encerra as sessões desse administrador. Ele aceita
somente contas `ADMIN`. Não há recuperação de senha por e-mail.

Endpoints de funcionários e operação:

- `POST /auth/login`, `POST /auth/logout`, `GET /auth/me`.
- `POST /auth/password`: troca a própria senha (qualquer funcionário).
- `POST /attendants`, `GET /attendants`, `PATCH /attendants/:id` (ADMIN).
- `PUT /attendants/:id/password`: redefine a senha de outro funcionário (ADMIN).
- `GET /queues/:queueId/tickets` e `POST /queues/:queueId/call-next`.
- `POST /tickets/:ticketId/start`.
- `POST /tickets/:ticketId/complete`.
- `POST /tickets/:ticketId/no-show`.

As operações usam a data de `America/Sao_Paulo`, respeitam FIFO e aceitam no máximo
um ticket `CALLED` ou `IN_SERVICE` por fila e data. A migration registra autor e
horários de chamada, início, conclusão e ausência; o banco aplica a unicidade com
índice parcial. Finalização e ausência liberam a fila para a próxima chamada.
As rotas públicas existentes de criação e acompanhamento de tickets permanecem
inalteradas.

### Links do Google Meet

No MVP, o atendente cria a reunião fora do Atendimento Smart e cadastra ou substitui
seu link manualmente. Não há integração com a API do Google Meet nem criação automática
de reuniões. O endpoint exige sessão de funcionário (`ADMIN` ou `ATTENDANT`) e aceita
somente HTTPS no host exato `meet.google.com`; o ticket precisa estar `CALLED` ou
`IN_SERVICE`.

```http
PUT /tickets/11111111-1111-4111-8111-111111111111/meeting-link
Authorization: Bearer <session_token>
Content-Type: application/json

{"meetingUrl":"https://meet.google.com/abc-defg-hij"}
```

A resposta inclui `ticketId`, `meetingUrl`, `meetingUrlUpdatedAt` e
`meetingUrlUpdatedBy`. A última atualização substitui também os dados de auditoria.
O cliente recebe link e horário somente em `GET /tickets/me` com seu token privado,
enquanto o ticket estiver chamado ou em atendimento; o responsável pela atualização
não é exposto. Nos estados `WAITING`, `COMPLETED`, `CANCELLED` e `NO_SHOW`, os dois
campos retornam `null`. A listagem de tickets do atendente
(`GET /queues/:queueId/tickets`) e as respostas das ações de atendimento seguem
a mesma regra: incluem `meetingUrl` e `meetingUrlUpdatedAt` somente com o ticket
chamado ou em atendimento, sem expor `meetingUrlUpdatedBy`.

Endpoints disponíveis:

- `GET /`: identificação básica do serviço.
- `GET /health`: verifica se o processo está respondendo.
- `GET /health/ready`: verifica efetivamente a conexão com PostgreSQL.
- `POST /queues`: cria uma fila (ADMIN).
- `GET /queues`: lista filas por data de criação decrescente.
- `GET /queues/:id`: consulta uma fila por UUID.
- `PATCH /queues/:id`: atualiza `name`, `description` e/ou `status` (ADMIN).
- `DELETE /queues/:id`: exclui uma fila sem tickets relacionados (ADMIN).
- `POST /queues/:queueId/tickets`: entra em uma fila ativa e cria uma senha.
- `GET /tickets/me`: consulta privadamente o ticket pelo token Bearer.
- `POST /tickets/me/cancel`: cancela privadamente um ticket em estado `WAITING`.

Uma fila possui `id`, `name`, `description`, `status`, `createdAt` e `updatedAt`.
Os status possíveis são `ACTIVE` e `INACTIVE`; o padrão é `ACTIVE`. O nome é
obrigatório, aparado nas extremidades e não pode ser vazio.

Criar, editar e excluir filas exige a sessão de um `ADMIN`, obtida em
`POST /auth/login`. Sem sessão válida, a API responde `401`; com sessão de
`ATTENDANT`, responde `403`. As consultas `GET /queues` e `GET /queues/:id`
são públicas.

Exemplo de criação:

```http
POST /queues
Authorization: Bearer <session_token>
Content-Type: application/json

{"name":"Recepção","description":"Atendimento geral"}
```

Exemplo de criação de ticket:

```http
POST /queues/11111111-1111-4111-8111-111111111111/tickets
Content-Type: application/json

{"customerName":"  Maria  "}
```

A resposta inclui `accessToken` uma única vez. Consultas e cancelamentos exigem
`Authorization: Bearer <token>`; o backend nunca persiste ou retorna o token original,
apenas seu hash SHA-256. O `customerName` é obrigatório, aparado e não pode ser vazio.

As respostas de entrada inválida usam HTTP `400`, sessão ausente ou inválida usa
`401`, permissão insuficiente usa `403`, filas inexistentes usam `404`,
tentativas de exclusão impedidas por tickets usam `409` e falhas inesperadas usam
`500`, sem expor detalhes do PostgreSQL.

A API escuta por padrão em `http://localhost:3000`. As rotas atuais usam `/queues`;
`/api/v1` permanece reservado para a futura organização versionada da API. A tabela
de tickets referencia `queues(id)` com `ON DELETE RESTRICT`.

No emulador Android, `localhost` aponta para o próprio emulador. Para acessar o
computador hospedeiro, use `http://10.0.2.2:3000` no emulador Android padrão. Em um
dispositivo físico, use o endereço IP do computador na rede local, com a porta `3000`.

Para parar o banco sem remover dados, execute `docker compose stop postgres`. Para
encerrar os recursos do Compose preservando o volume, execute `docker compose down`;
não use `docker compose down -v` neste ambiente.

### Arquitetura planejada

| Componente | Tecnologia | Responsabilidade |
|---|---|---|
| Frontend | Flutter | Interface e interação com o usuário |
| Estado reativo | Signals | Gerenciamento do estado da aplicação |
| Backend | Node.js + TypeScript + Fastify | API e regras de negócio |
| Banco de dados | PostgreSQL | Persistência centralizada |
| Comunicação | REST | Requisições e operações da aplicação |
| Atualização em tempo real | WebSocket | Sincronização das informações da fila |
| Plataforma inicial | Android | Execução da aplicação móvel |
| Compatibilidade futura | iOS | Possível expansão da aplicação |

## Arquitetura conceitual

A arquitetura prevista separa a interface, o gerenciamento de estado, a comunicação e a persistência:

```text
┌─────────────────────────────┐
│       Aplicativo Flutter    │
│                             │
│       Interface (UI)        │
│              ↓              │
│       Signals (Estado)      │
└──────────────┬──────────────┘
               │
          REST / WebSocket
               │
               ↓
┌─────────────────────────────┐
│       Backend Node.js       │
│                             │
│       TypeScript            │
│       Fastify               │
│       Regras de negócio     │
│       Autenticação          │
│       Controle de acesso    │
└──────────────┬──────────────┘
               │
               ↓
┌─────────────────────────────┐
│        PostgreSQL           │
│                             │
│       Dados centralizados   │
│       Filas e atendimentos  │
│       Usuários e eventos    │
└─────────────────────────────┘
```

O backend será a autoridade sobre as regras de negócio e os dados persistidos. O Signals será responsável pelo estado reativo da interface, não pela garantia de consistência entre diferentes dispositivos.

## Estrutura do código

O código fonte é organizado por funcionalidade:

```text
.
├── android/ ios/ web/ ...       # Projetos de cada plataforma gerados pelo Flutter
├── assets/brand/                # Logotipos e ícone do aplicativo
├── docs/identidade-visual/      # Manual de identidade visual
├── backend/                     # API Node.js (Fastify), banco e testes do backend
│   ├── migrations/              # Migrações SQL versionadas
│   ├── scripts/                 # Script de criação do primeiro administrador
│   ├── src/
│   │   ├── config/              # Variáveis de ambiente e CORS
│   │   ├── database/            # Conexão e execução das migrações
│   │   └── modules/             # auth, attendants, queues, tickets, operations
│   └── test/                    # Testes (*.test.ts) e integração (*.integration.ts)
├── lib/
│   ├── main.dart                # Ponto de entrada e criação dos controllers
│   ├── core/
│   │   ├── config/              # URL da API (API_BASE_URL)
│   │   ├── errors/              # ApiException e tipos de erro
│   │   ├── network/             # Cliente HTTP
│   │   ├── refresh/             # Atualização automática periódica das telas
│   │   └── serialization/       # Conversão de datas
│   ├── theme/                   # Cores e tema (identidade visual)
│   └── features/
│       ├── home/                # Tela inicial (cliente ou atendente)
│       ├── queue/               # Cliente: filas, senha, cancelamento e link
│       ├── auth/                # Login e sessão dos funcionários
│       ├── operations/          # Atendente: tickets e ações de atendimento
│       └── admin/               # Administrador: atendentes e filas
├── test/
│   ├── core/                    # Testes da infraestrutura
│   ├── features/                # Testes por funcionalidade (mesma divisão de lib/)
│   ├── queue_controller_test.dart
│   └── widget_test.dart         # Fluxos completos pelo aplicativo
├── docker-compose.yml           # PostgreSQL local
├── analysis_options.yaml
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

Cada funcionalidade segue a mesma divisão: `data/` (repositórios que chamam a
API), `models/` (conversão do JSON), um controller com o estado em Signals e as
páginas da interface.

## Pré-requisitos

Para desenvolver e executar o frontend localmente:

- Flutter 3.24.3 ou versão compatível com o projeto.
- Dart SDK compatível com a restrição `^3.5.3`.
- VS Code com as extensões Flutter e Dart, ou Android Studio.
- Android SDK para compilação e testes Android.
- Google Chrome para execução e testes Web.
- Dispositivo Android físico ou emulador para validação nativa.
- Git para controle de versão.

O Android Studio não é obrigatório quando o ambiente Flutter, o Android SDK e as ferramentas necessárias já estão configurados.

Verifique a instalação do Flutter:

```bash
flutter doctor -v
```

Verifique a versão do Flutter e do Dart:

```bash
flutter --version
dart --version
```

## Instalação e execução

### Clonar o repositório

```bash
git clone https://github.com/msandrade-dev/fila-atendimento.git
cd fila-atendimento
```

### Instalar as dependências

```bash
flutter pub get
```

### Configurar a URL da API

A URL-base pode ser definida em tempo de execução com `--dart-define`. Sem essa
configuração, o padrão de desenvolvimento é `http://localhost:3000`.

No emulador Android padrão, use o endereço do computador hospedeiro:

```bash
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000
```

Em um dispositivo físico, substitua pelo endereço IP da máquina na rede local:

```bash
flutter run --dart-define=API_BASE_URL=http://IP_DA_MAQUINA:3000
```

A URL deve usar `http` ou `https`, incluir host e porta quando necessário e não
conter credenciais, query ou fragmento.
O tráfego HTTP sem criptografia é permitido apenas nas variantes Android
`debug` e `profile` para o backend local; builds de produção devem usar HTTPS.

### Fluxo do cliente e credencial privada

O aplicativo lista somente filas `ACTIVE`. Ao entrar, o nome é aparado e enviado
ao backend, que retorna a senha e o token privado. O token persiste em
`flutter_secure_storage` e é usado como `Authorization: Bearer` para consultar
ou cancelar o próprio ticket; não é salvo em preferências comuns nem exibido na
interface. A exclusão da credencial é tentada quando o backend a rejeita, após
o cancelamento ser confirmado ou quando o cliente pega uma nova senha depois de
encerrado o atendimento. Se o armazenamento seguro falhar, a limpeza permanece
pendente até uma nova tentativa no aplicativo.

O link de reunião é apenas lido de `meetingUrl` na consulta do ticket e aberto
com `url_launcher` quando fornecido pelo backend. A reunião continua sendo
criada manualmente pelo atendente.

As dependências de armazenamento seguro e abertura de links são
`flutter_secure_storage` e `url_launcher`; suas versões resolvidas ficam
registradas em `pubspec.lock`. Instale-as junto às demais dependências com
`flutter pub get`.

### Executar no Chrome

```bash
flutter run -d chrome
```

A execução no Chrome permite desenvolver e validar a interface, os componentes Flutter e os comportamentos que não dependam exclusivamente de recursos nativos do Android.

É possível utilizar o modo de dispositivo do Chrome DevTools para visualizar a aplicação em dimensões de telas móveis.

Essa simulação não substitui a validação em um dispositivo Android.

### Executar no Android

Verifique os dispositivos disponíveis:

```bash
flutter devices
```

Execute no dispositivo desejado:

```bash
flutter run -d <id-do-dispositivo>
```

O identificador deverá corresponder a um dispositivo físico ou emulador reconhecido pelo Flutter.

## Testes e qualidade

### Análise estática

```bash
flutter analyze
```

### Executar todos os testes

```bash
flutter test
```

Os testes da infraestrutura HTTP podem ser executados com:

```bash
flutter test test/core
```

### Executar somente os testes do fluxo da fila

```bash
flutter test test/queue_controller_test.dart
```

### Executar somente os testes de widget

```bash
flutter test test/widget_test.dart
```

### Executar um teste pelo nome

```bash
flutter test test/widget_test.dart --plain-name "exibe a tela inicial e orienta o cliente às filas"
```

Os testes cobrem modelos e conversão JSON, filtragem de filas ativas,
requisições autenticadas, erros HTTP, persistência abstraída da credencial,
restauração do ticket, cancelamento, os fluxos de entrada, consulta e abertura
do link na interface, as ações de atendimento (chamar, iniciar, finalizar e
registrar ausência), o cadastro do link da reunião pelo atendente, a gestão de
atendentes e de filas pelo administrador, a troca e a redefinição de senha dos
funcionários e a atualização automática das telas. Os testes usam clientes HTTP simulados e não exigem um
backend real ou tokens reais.

Toda nova funcionalidade deverá possuir testes adequados ao comportamento implementado.

## Build

### Gerar APK de depuração

```bash
flutter build apk --debug
```

### Gerar APK de versão Release

```bash
flutter build apk --release
```

O APK Release será gerado, normalmente, em:

```text
build/app/outputs/flutter-apk/app-release.apk
```

Os artefatos gerados no diretório `build/` não devem ser versionados no Git.

## Organização da implementação futura

A evolução do projeto deverá preservar a separação de responsabilidades.

As principais áreas previstas são:

- **UI:** telas e componentes visuais.
- **Estado:** Signals e gerenciamento reativo da interface.
- **Modelos:** representação de estabelecimentos, usuários, filas e atendimentos.
- **Serviços:** comunicação com o backend por REST e WebSocket.
- **Backend:** autenticação, autorização, regras de negócio e processamento das operações.
- **Persistência:** armazenamento centralizado dos dados em PostgreSQL.

Essa organização deverá permitir testar e evoluir cada componente sem criar acoplamento excessivo entre interface e infraestrutura.

## Fluxos conceituais do sistema

Os fluxos abaixo já estão implementados. A fila é aberta e fechada ao ativá-la
ou desativá-la na área do administrador; o estado "pausada" ainda não existe.

### Fluxo básico do cliente

```text
Cliente solicita entrada na fila
              ↓
Sistema verifica se a fila está aberta
              ↓
Sistema registra a participação
              ↓
Cliente recebe senha e token de acesso
              ↓
Cliente acompanha sua posição e status
              ↓
Atendente chama o próximo cliente
              ↓
Cliente comparece para atendimento
              ↓
Atendimento é iniciado
              ↓
Atendimento é finalizado
```

O cliente também poderá cancelar sua participação enquanto estiver aguardando.

### Fluxo básico do estabelecimento

```text
Administrador abre a fila
              ↓
Atendente visualiza os clientes aguardando
              ↓
Atendente chama o próximo cliente
              ↓
Cliente comparece?
         ↙           ↘
       Sim            Não
        ↓              ↓
Inicia atendimento   Registra ausência
        ↓
Finaliza atendimento
        ↓
Sistema atualiza a fila
```

## Convenções de desenvolvimento

- Utilizar Dart seguindo as recomendações oficiais e as regras do `flutter_lints`.
- Preferir construtores `const` quando os valores forem conhecidos em tempo de compilação.
- Preservar o uso de Material 3.
- Manter as mensagens da interface em português.
- Utilizar imports por pacote nos testes, como `package:fila_atendimento/...`.
- Organizar novas telas e componentes em arquivos próprios dentro de `lib/features/`.
- Adicionar testes para comportamentos visíveis e regras importantes.
- Não versionar diretórios de build, caches ou artefatos gerados.
- Não implementar regras de negócio críticas exclusivamente no frontend.
- Preservar a consistência dos dados no backend.
- Documentar alterações relevantes na arquitetura e nas regras de negócio.

## Repositório e colaboração

Repositório GitHub:

https://github.com/msandrade-dev/fila-atendimento

Antes de enviar alterações, execute:

```bash
flutter analyze
flutter test
git diff --check
```

Recomenda-se desenvolver novas funcionalidades em branches específicas:

```bash
git switch -c feature/nome-da-funcionalidade
```

Revise cuidadosamente os arquivos modificados antes de adicionar alterações ao staging:

```bash
git status
git diff
```

As operações de staging, commit e push são realizadas manualmente pelo responsável pelo projeto, somente após a revisão das alterações. O Copilot não deve executar essas operações.

Adicione somente os arquivos revisados ao staging:

```bash
git add caminho/do/arquivo
```

Confira exatamente o que será incluído no commit:

```bash
git status
git diff --cached
git diff --cached --check
```

Após a revisão, registre o commit:

```bash
git commit -m "Descrição breve da alteração"
```

Confira o resultado:

```bash
git status
git log -1 --oneline
```

Enviar a branch para o GitHub:

```bash
git push -u origin feature/nome-da-funcionalidade
```

Em seguida, abrir um Pull Request para revisão e integração na branch principal.

## Melhorias futuras

Após a conclusão e validação do MVP, o projeto poderá evoluir com:

- Múltiplos estabelecimentos e filiais.
- Múltiplas filas e categorias de atendimento.
- Agendamento de atendimentos.
- Painel administrativo ampliado.
- Relatórios e estatísticas de atendimento.
- Estimativa de tempo de espera.
- Notificações push.
- Integração com WhatsApp.
- Publicação para iOS.
- Configurações personalizadas por estabelecimento.
- Implantação do backend em ambiente de nuvem.

Essas melhorias dependerão da avaliação das necessidades do produto e da evolução da arquitetura.

## Licença

Este projeto ainda não possui uma licença definida.

## Regras de nome, data, concorrência e token dos tickets

As senhas dos tickets são independentes por fila e reiniciadas por data. A data de atendimento é calculada no fuso `America/Sao_Paulo` e armazenada como `DATE`; timestamps persistidos usam `TIMESTAMPTZ`. O número é protegido por bloqueio transacional da linha da fila e por unicidade em `(queue_id, service_date, ticket_number)`.
