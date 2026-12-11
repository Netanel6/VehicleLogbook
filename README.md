# VehicleLogbook · יומן רכב

VehicleLogbook is a digital logbook for teams whose drivers regularly switch vehicles. Drivers record shifts and service visits on an iPhone. Administrators use a web dashboard to look up a vehicle by license plate and review its recorded activity.

## Why it was built

When several people use the same vehicles, shift times, odometer readings, and service handovers can end up scattered across messages and notes. VehicleLogbook brings those records together by license plate. It answers when a vehicle was checked out or returned, how far it travelled during a completed shift, and which service milestones were recorded. A shift identifies the registered holder for that period. The timeline reflects recorded actions and their server timestamps.

## Screenshots

The iPhone app and web admin use Hebrew interfaces. The screenshots show demo data. Select any image to see it at full size.

### iPhone driver app

| **Active shift** | **Service events** | **Shift history** |
| :---: | :---: | :---: |
| <a href="docs/screenshots/VehicleLogbook-01-Active-shift%281%29.png"><img src="docs/screenshots/VehicleLogbook-01-Active-shift%281%29.png" width="220" alt="iPhone home showing an active shift"></a> | <a href="docs/screenshots/VehicleLogbook-02-Service-events%281%29.png"><img src="docs/screenshots/VehicleLogbook-02-Service-events%281%29.png" width="220" alt="iPhone list of recent service events"></a> | <a href="docs/screenshots/VehicleLogbook-03-Shift-history%281%29.png"><img src="docs/screenshots/VehicleLogbook-03-Shift-history%281%29.png" width="220" alt="iPhone history showing the opening and closing odometer readings"></a> |

| **Settings** | **New service event** |
| :---: | :---: |
| <a href="docs/screenshots/VehicleLogbook-04-Settings.png"><img src="docs/screenshots/VehicleLogbook-04-Settings.png" width="220" alt="iPhone settings with shift reminder controls"></a> | <a href="docs/screenshots/VehicleLogbook-05-New-service-event.png"><img src="docs/screenshots/VehicleLogbook-05-New-service-event.png" width="220" alt="iPhone service event form with vehicle photo slots"></a> |

### Web administration

| **Shift workspace** | **Service events** |
| :---: | :---: |
| <a href="docs/screenshots/admin-shifts.png"><img src="docs/screenshots/admin-shifts.png" width="440" alt="Web admin dashboard with open shifts and recent closures"></a> | <a href="docs/screenshots/admin-service-events.png"><img src="docs/screenshots/admin-service-events.png" width="440" alt="Web admin dashboard with recorded service milestones"></a> |

## What it does

| iPhone driver app | Web administration |
| --- | --- |
| Open or close a shift with a license plate, odometer reading, and optional notes. Each driver can have one open shift. | Monitor open shifts grouped by plate, flag overlapping records, and filter recent closed shifts by driver, plate, or date. |
| Record a service visit independently of a shift. Log arrival, handover, pickup, and departure as applicable, with optional photos of the vehicle. Add arrival and departure odometer readings and edit your own events. | Review recent service events and their milestones. View photos when Firebase Storage is configured and the user has access. |
| Review personal shift and service history, share Excel workbooks, and set local reminders for an open shift. | Search the timeline for an exact license plate across shifts and service events. Download that timeline as CSV or Excel. |

History and exports use Israel local time (`Asia/Jerusalem`), including daylight-saving changes. Distance is calculated from the opening and closing odometer readings.

## How it is built

| Component | Stack and responsibility |
| --- | --- |
| [iOS driver app](apps/ios/) | SwiftUI, Swift Observation, and Swift concurrency. Views call feature models and injected repositories. The local `StarterCore` Swift package contains shared iOS logic for reminders, distance, and Excel export. |
| [Web admin](apps/admin/) | Next.js App Router, React, and TypeScript. The `/shifts` workspace uses feature-local presentation, domain, and Firebase adapter modules. The browser subscribes to records and creates export files locally. |
| [Firebase](infra/firebase/) | Authentication supplies user identities, Firestore stores memberships, profiles, shifts and service events, and Storage holds optional service photos. Rules enforce driver ownership and admin read access. |
| [GitHub Actions](.github/workflows/) | Independent validation for the iOS and web apps. Each app has its own dependencies and build commands. |

Opening and closing a shift use Firestore transactions to update the shift and its active pointer together. Service milestones are recorded individually with server timestamps. The service record is saved before photo uploads, so drivers can report a visit without photos and, while the form remains open, retry an upload without creating another event.

### Project diagrams

- [User flow](docs/screenshots/VehicleLogbook-User-Flow.png): how drivers log shifts and service events, and how admins review them.
- [Architecture](docs/screenshots/VehicleLogbook-Architecture%20%281%29.png): how the iPhone app, web dashboard, and Firebase fit together.

## Run locally

Start the Firebase Emulator Suite from the repository root. Install the Firebase CLI and Java 21+, then run:

```sh
firebase emulators:start --project demo-vehiclelogbook --only auth,firestore,storage
```

Create synthetic Email/Password users and provision a `members/{uid}` document with the appropriate `driver` or `admin` role. See the [Firebase setup and data contract](infra/firebase/README.md).

### Web admin

Use Node 24 and npm 11. The exact development versions are in [the admin README](apps/admin/README.md).

```sh
cd apps/admin
npm ci
NEXT_PUBLIC_VEHICLE_FIREBASE_MODE=emulator npm run dev
```

Open [localhost:3000/shifts](http://localhost:3000/shifts) and sign in with the synthetic admin account.

### iPhone simulator

Install Xcode and XcodeGen on macOS, then generate the Xcode project:

```sh
cd apps/ios
xcodegen generate
open VehicleLogbook.xcodeproj
```

Select **VehicleLogbook-Emulator**, run on an iPhone simulator, and sign in with the synthetic driver account. See the [iOS README](apps/ios/README.md) for simulator signing and build checks.

## Development and scope

| Area | Where to start |
| --- | --- |
| Product requirements and implementation status | [Project context](docs/PROJECT_CONTEXT.md) |
| iOS checks | `swift test` in `apps/ios`, then the [simulator build](apps/ios/README.md#validate) |
| Web checks | `npm run check` and `npm run docs:check` in `apps/admin` |
| Firebase rules and emulator checks | [Firebase setup](infra/firebase/README.md) |

The clients support a local emulator and a dedicated Firebase development configuration. Future scope includes license-plate OCR, historical corrections with an audit trail, and email delivery.

