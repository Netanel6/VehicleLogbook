# VehicleLogbook product context

## Confirmed requirements
One driver initially, plus an administrator; allow future isolated users.
iPhone SwiftUI app and React/TypeScript web administration sharing Firebase.
Driver changes vehicles. Manual plate input and optional OCR; mileage required at shift
start/end, notes, editable historical times with an audit trail. Photos always optional.
Service reports may exist without a shift: garage, wash, tires, fuel device installation,
or other. Configured place or free text. Record arrival/departure separately from handover
and return. Optional photos, receipts and handover evidence. Navigation available; GPS
capture optional. No notifications. Search vehicle history by date/time. State only the
recorded vehicle holder, never infer the actual driver. Manual email sending: select one
or several reports and recipients from a managed list. No fixed recipient in code.
Admin manages places, service types, recipients, reports and permissions.

## Proposed next increment
Agree on Firestore schema, event time versus recorded time, audit writes, authorization,
and offline behavior. Then implement login and one complete open/close shift flow across
both apps. Implement service custody, history, attachments/OCR and email afterwards.

## Current implementation
Scaffolding only. Demos retained to keep buildable baselines; not business features.
No Firebase dependencies, project IDs, live credentials, auth, database rules or deployments.
No shared executable Swift/TypeScript domain package. Document wire contracts centrally
when implemented, and validate each platform against the same fixtures.

## Provenance
WebStarter: f9bfb1ef4327f4c82060c830df278ecd2f37defb.
iOSStarter: fa086ab50b47f3be24ef51c3d95689ccff231a01.
Source repositories remain unchanged. Source validation is not product validation.

## Validation
Admin: npm ci, typecheck, lint/boundaries, formatting, 54 unit/component tests and docs checks passed locally (Node 24.22.3, npm 11.19.1). Production build passed on retry after Next.js emitted a known-security-vulnerability warning; upgrading the inherited version is a release blocker. Browser E2E and product iOS build not run locally. This environment has no Xcode/Swift. Root CI provides those checks.
