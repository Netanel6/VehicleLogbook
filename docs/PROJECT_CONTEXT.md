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

## Current implementation

Firebase Email/Password sign-in, driver/admin roles, atomic shift opening and closing
with one active shift per driver, and a real-time admin shifts list. See the
[Firebase data contract and setup](../infra/firebase/README.md). The inherited catalog
is a separate starter demonstration. No applications or production data are deployed.

Service events can be recorded without a shift: the driver records arrival and,
if applicable, handover, pickup and departure as separate server timestamps.
The administrator can monitor events alongside shifts. Editable historical event
times, audit history, service-place presets, OCR and manual email delivery are not yet
implemented. Optional iOS photos for four sides are supported by the local Storage
emulator; no cloud bucket or Storage rules were deployed for this change.

## Provenance
WebStarter: f9bfb1ef4327f4c82060c830df278ecd2f37defb.
iOSStarter: fa086ab50b47f3be24ef51c3d95689ccff231a01.
Source repositories remain unchanged. Source validation is not product validation.

## Validation

Web: type checks, lint, formatting, 54 tests, documentation links and production build
passed. Upgraded Next.js to 16.5.0 and pinned gRPC to a patched compatible release;
`npm audit --omit=dev` found no vulnerabilities on the tested lockfile.
Swift package: 3 tests passed. Firebase Emulator Suite verified the opening and
closing lifecycle, the single active shift, admin queries and blocked unauthorized
writes. This does not verify a customer's account or a physical iPhone.
