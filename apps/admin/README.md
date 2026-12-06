# VehicleLogbook Admin

The web administration interface for [VehicleLogbook](../../README.md). It gives
authorized administrators a read-only view of vehicle shifts and service events,
with exact license-plate search and exports.

## Run locally

Use Node **24.16.0** and npm **11.13.0** (see `.nvmrc` and `packageManager`).
Start the Firebase emulators from the repository root and provision a synthetic
user with the `admin` role. See [Firebase setup](../../infra/firebase/README.md).

From `apps/admin`:

```sh
npm ci
NEXT_PUBLIC_VEHICLE_FIREBASE_MODE=emulator npm run dev
```

Open [localhost:3000/shifts](http://localhost:3000/shifts). For the dedicated
development Firebase project, use the local
configuration in [`.env.example`](.env.example) and the Firebase setup guide.

## Workspace

- **Shifts** groups open shifts by plate and flags multiple open records on a
  vehicle. Recent closures can be filtered by driver, plate, and Israel date.
- **Service events** shows the visit type, place, and recorded milestones.
  Photo previews and galleries use authenticated Storage reads.
- **Vehicle history** searches by exact normalized plate across shifts and
  service events. CSV and Excel files are generated in the browser and report
  timestamps in Israel local time.

The Next.js route composes the workspace. Feature code under
`src/feature/shifts` separates presentation, domain types and export logic, and
Firebase adapters. The inherited catalog is available at `/catalog` for starter
development and browser checks.

## Validate

```sh
npm run check
npm run docs:check
```

`npm run check` runs type checking, lint, format checks, unit tests, and a
production build. For browser checks, install the Playwright browser binaries,
then run `npm run test:e2e`. The checked-in Playwright scenarios exercise the
inherited catalog. See the [Firebase setup](../../infra/firebase/README.md) for
the product's emulator integration checks.

## Documentation

| File                                               | Purpose                                      |
| -------------------------------------------------- | -------------------------------------------- |
| [Project context](docs/PROJECT_CONTEXT.md)         | Admin features and data visibility           |
| [Architecture](docs/ARCHITECTURE.md)               | Application boundaries and state conventions |
| [Decisions](docs/DECISIONS.md)                     | Design tradeoffs and revisit conditions      |
| [Catalog contract](docs/WEB_CONTRACT.md)           | Inherited catalog API contract               |
| [Implementation plan](docs/IMPLEMENTATION_PLAN.md) | Starter delivery and validation gates        |
| [Adoption](docs/ADOPTION.md)                       | Inherited starter maintenance                |
