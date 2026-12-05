# VehicleLogbook

Native SwiftUI driver app and React/TypeScript (Next.js) administration app in one repository.
The first product flow adds Firebase sign-in, opening/closing shifts in SwiftUI,
and a live read-only list at the web admin’s `/shifts` route. No apps are deployed.
See [Firebase setup](infra/firebase/README.md).

## Admin
```sh
cd apps/admin
npm ci
npm run dev
```
Use the Node/npm versions declared by apps/admin. See apps/admin/README.md for checks.

## iOS (Mac + Xcode)
```sh
cd apps/ios
brew install xcodegen
xcodegen generate
open VehicleLogbook.xcodeproj
```
Select the VehicleLogbook scheme. Configure your team for a device build.
The bundle identifier com.netanelamar.vehiclelogbook is registered in the dedicated Firebase development project.

## Layout
- apps/ios: SwiftUI product app and local Swift package.
- apps/admin: independent Next.js admin app, with its own package-lock.json.
- infra/firebase: shared backend rules, data contract and setup.
- docs: product requirements and decisions.
- .github/workflows: independent admin/iOS validation jobs.

No additional monorepo framework or root npm workspace is required. Run commands inside
an app, or use npm --prefix apps/admin. Deployments are not automatic.
See [project context](docs/PROJECT_CONTEXT.md).
