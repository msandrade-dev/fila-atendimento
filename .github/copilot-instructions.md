# Copilot instructions

## Project overview

Queue management app for a single establishment (academic project, UFBA). Customers join a queue without an account and follow their ticket; attendants call and serve customers; administrators manage attendants and queues. All user-facing text is in Portuguese.

The repository has two parts:

- **Flutter app** at the repository root: package `fila_atendimento`, Dart SDK `^3.5.3`, Flutter **3.24.3** (stable). Do not upgrade Flutter or run `flutter upgrade`: a newer SDK rewrites `pubspec.lock` and `analysis_options.yaml` for the whole team.
- **Backend** in `backend/`: Node.js 22+, TypeScript, Fastify, zod and `pg`, with PostgreSQL 16 started by `docker-compose.yml`. The app talks to it over REST (`API_BASE_URL`, default `http://localhost:3000`).

## App structure (`lib/`)

- `main.dart`: `FilaAtendimentoApp` creates the repositories and controllers. Every controller is an optional constructor parameter so tests can inject fakes.
- `core/config`: `ApiConfig`, reads `--dart-define=API_BASE_URL`.
- `core/errors`: `ApiException` and `ApiErrorKind` (validation, authentication, authorization, notFound, conflict, connection, timeout and others).
- `core/network`: `ApiClient`, the HTTP client used by every repository.
- `core/refresh`: `PeriodicRefresh`, which refreshes screens every few seconds and pauses while the app is hidden.
- `theme/`: Material 3 theme and `AtendimentoSmartColors` (visual identity in `docs/identidade-visual/`).
- `features/<feature>/`: `data/` repositories call the API, `models/` parse and validate JSON (throwing `FormatException`), `*_controller.dart` holds state, and `*_page.dart` holds the UI.
  - `home`: entry screen (customer or attendant).
  - `queue`: customer flow. Active queues, joining, ticket tracking, cancellation, meeting link, and a new ticket after the service ends.
  - `auth`: staff login and session (`AuthController`, `withAuthenticatedRequest`).
  - `operations`: attendant flow. Tickets of the day, call next, start, complete, no-show, meeting link.
  - `admin`: ADMIN-only area for managing attendants and queues.

## Backend structure (`backend/`)

- `src/app.ts`: `buildApp(dependencies)` registers routes only for the services it receives (used by tests).
- `src/modules/<module>/`: `routes.ts` (zod validation), `service.ts`, `repository.ts` (SQL), `types.ts`, `errors.ts`. Modules: `auth`, `attendants`, `queues`, `tickets`, `operations`.
- `migrations/`: versioned SQL. `scripts/create-admin.ts`: creates the first administrator (`npm run admin:create`).
- Errors are returned as `{"error": {"code", "message"}}` with Portuguese messages.
- Staff send `Authorization: Bearer <session_token>`. Use `createAuthenticationPreHandler` and `requireAdmin` from `modules/auth/prehandlers.ts`. Public routes: `GET /queues`, `GET /queues/:id`, `POST /queues/:queueId/tickets`, and `/tickets/me` (authenticated by the customer's private ticket token).

## Commands

App (repository root):

```bash
flutter pub get
flutter analyze
flutter test
flutter test test/widget_test.dart --plain-name "exibe a tela inicial e orienta o cliente às filas"
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:3000
```

Backend:

```bash
docker compose up -d postgres      # from the repository root
cd backend
npm install
npm run dev
npm test
npm run lint
npm run typecheck
npm run format:check
npm run test:integration           # needs TEST_DATABASE_URL pointing to a database whose name ends in _test
```

## Code conventions

- Follow the active `flutter_lints` rules and prefer `const` constructors; do not disable a lint globally for a local exception.
- Keep Material 3 and the existing theme, colors, spacing and icons when adding screens.
- Use Portuguese for user-facing strings and test expectations; keep identifiers in English and Dart naming conventions.
- **State:** use Signals (`signal`, `SignalBuilder`). Controllers return the pending future for duplicate requests and use generation or version counters to discard stale responses. Keep this pattern when adding async operations.
- **Errors:** map `ApiException` kinds to clear Portuguese messages. Never show raw backend, HTTP or storage details in the UI.
- **Secrets:** the customer ticket token and the staff session token are stored only with `flutter_secure_storage`, sent only as Bearer headers, and never logged or displayed.
- Give interactive and asserted widgets a `Key`. Widget tests rely on them.
- **Tests:** every behavior change needs tests.
  - App tests mock HTTP with `MockClient` and import code with `package:fila_atendimento/...`; they never need a real backend.
  - Backend unit tests use `app.inject` with in-memory repositories. Integration tests live in `*.integration.ts`.
- **Backend:**
  - Validate input with zod `.strict()` schemas.
  - Routes that change data must require authentication, and ADMIN where appropriate.
  - Business rules and consistency belong to the backend, not only to the app.
- Keep generated platform files and build artifacts out of feature changes.

## Safety rules

- Never commit `backend/.env` or `.env`.
- Never run `docker compose down -v`; it deletes the database volume.
- Staging, commit and push are done manually by the project owner after reviewing the changes. Do not run `git add`, `git commit` or `git push`.
