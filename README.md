# VehicleLogbook

Native SwiftUI driver app and React/TypeScript (Next.js) administration app in one repository.
This commit establishes product scaffolding. Both apps still contain removable catalog demos.
Authentication, shifts, service reports and Firebase are NOT implemented or deployed yet.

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
The bundle identifier com.netanelamar.vehiclelogbook is a placeholder pending Firebase setup.

## Layout
- apps/ios: SwiftUI product app and local Swift package.
- apps/admin: independent Next.js admin app, with its own package-lock.json.
- infra/firebase: planned shared backend; no live resources configured.
- docs: product requirements and decisions.
- .github/workflows: independent admin/iOS validation jobs.

No additional monorepo framework or root npm workspace is required. Run commands inside
an app, or use npm --prefix apps/admin. Deployments are not automatic.
See [project context](docs/PROJECT_CONTEXT.md).
