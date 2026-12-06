# VehicleLogbook · יומן רכב

VehicleLogbook is a digital logbook for teams whose drivers regularly switch vehicles. Drivers record shifts and service visits on an iPhone. Administrators use a web dashboard to look up a vehicle by license plate and review its recorded activity.

## Why it was built

When several people use the same vehicles, shift times, odometer readings, and service handovers can end up scattered across messages and notes. VehicleLogbook brings those records together by license plate. It answers when a vehicle was checked out or returned, how far it travelled during a completed shift, and which service milestones were recorded. A shift identifies the registered holder for that period. The timeline reflects recorded actions and their server timestamps.

## Screenshots

The app and dashboard use Hebrew interfaces. The screenshots show synthetic records.

### iPhone driver app

These captures show the [iOS redesign under review](https://github.com/Netanel6/VehicleLogbook/tree/feature/ios-figma-vehiclelogbook), recorded on an iPhone simulator.

| Active shift | Shift history | Service events |
| --- | --- | --- |
| [![iPhone driver home with an active shift](docs/screenshots/ios-active-shift.png)](docs/screenshots/ios-active-shift.png) | [![iPhone shift history with a completed shift and distance](docs/screenshots/ios-shift-history.png)](docs/screenshots/ios-shift-history.png) | [![iPhone service events and the action to record a visit](docs/screenshots/ios-service-events.png)](docs/screenshots/ios-service-events.png) |

### Web administration

The dashboard views below were rendered in Chromium from the application components with synthetic records.

| Shift workspace | Service events |
| --- | --- |
| [![Admin dashboard with open shifts and recent closures](docs/screenshots/admin-shifts.png)](docs/screenshots/admin-shifts.png) | [![Admin dashboard with service milestones](docs/screenshots/admin-service-events.png)](docs/screenshots/admin-service-events.png) |

## What it does

| iPhone driver app | Web administration |
| --- | --- |
| Open or close a shift with a license plate, odometer reading, and optional notes. Each driver can have one open shift. | Monitor open shifts grouped by plate, flag overlapping records, and filter recent closed shifts by driver, plate, or date. |
| Record a service visit independently of a shift. Log arrival, handover, pickup, and departure as applicable, with optional photos of the vehicle. | Review recent service events and their milestones. View photos when Firebase Storage is configured and the user has access. |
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
