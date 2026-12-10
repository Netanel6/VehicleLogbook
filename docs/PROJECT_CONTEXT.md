# VehicleLogbook product context

VehicleLogbook records the use and servicing of vehicles that change hands.
The initial workflow serves a driver and an administrator. The data model
isolates each driver's records while giving administrators a cross-vehicle view.

## Implemented workflows

**Driver.** The iPhone app handles Email/Password sign-in, a display-name profile,
and shift opening and closing. The driver enters a license plate when opening
a shift and an odometer reading at each boundary, with an optional note.
The plate is read-only once the shift is open. Firebase keeps at most
one open shift per driver. The app shows personal history, exports Excel
workbooks, and supports configurable local shift reminders.

**Service.** A driver can record a visit with or without an open shift. The
driver enters the plate, service category, and place, then records arrival and,
when applicable, handover, pickup, and departure. Both editable iOS plate fields
offer manual entry or live on-device camera OCR with automatic fill and focus. The app can attach optional
front, right, rear, and left photos. Firebase confirms the event independently of
the photos. Arrival and departure odometers are optional; equal readings are
valid. Drivers can correct the service type, place, note and mileage on their
own records, without altering the vehicle, driver, photos or recorded stages.

**Administration.** The web workspace groups open shifts by plate, filters
recent closures and service visits, and queries a vehicle's exact plate across
both record collections. Administrators can review photos with configured
Storage access and download CSV or Excel timelines. Records show the registered
holder and the times at which the server recorded actions.

**Shared backend.** Firebase Authentication provides identities. Firestore
stores role memberships, driver profiles, and activity. Storage holds the
optional service photos. The [Firebase data contract](../infra/firebase/README.md)
describes the security rules, local emulator and development configuration.

## Planned scope

- Historical corrections with an audit trail.
- Configurable service places and types, receipt attachments, and manually
  emailing selected records to recipients from a managed list.

## Repository and validation

VehicleLogbook combines the independently maintained apps in one repository.
The web app was adopted from WebStarter at `f9bfb1ef4327f4c82060c830df278ecd2f37defb`.
The iOS app was adopted from iOSStarter at `fa086ab50b47f3be24ef51c3d95689ccff231a01`.

Use the app-local checks in the [iOS README](../apps/ios/README.md) and
[admin README](../apps/admin/README.md). GitHub Actions definitions are in
[.github/workflows](../.github/workflows/). The emulator checks in the
[Firebase setup guide](../infra/firebase/README.md) exercise product workflows
with disposable test identities.
