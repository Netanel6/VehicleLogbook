# VehicleLogbook Firebase

Run local Auth and Firestore with a demo project (Firebase CLI and Java 21+):

```sh
(cd apps/admin && npm ci)
firebase emulators:exec --project demo-vehiclelogbook --only auth,firestore "node apps/admin/scripts/test-vehicle-firebase.mjs"
firebase emulators:start --project demo-vehiclelogbook --only auth,firestore
```

Create synthetic Auth users and seed `members/<uid>` with `role: "driver"` or
`role: "admin"` using privileged emulator tooling. For the admin, run
`NEXT_PUBLIC_VEHICLE_FIREBASE_MODE=emulator npm run dev` in `apps/admin`
and open `/shifts`. In Xcode, select `VehicleLogbook-Emulator` for simulator runs.
This build still uses loopback Firebase when opened from the simulator Home
Screen. Use the regular `VehicleLogbook` scheme for Firebase development cloud.
Do not reuse real credentials or records.

## Development cloud

The dedicated project is `vehiclelogbook-netanel-dev` (Firestore Standard, Tel Aviv
`me-west1`; Email/Password Authentication). Registered clients:
VehicleLogbook Admin (web) and VehicleLogbook iOS (`com.netanelamar.vehiclelogbook`).
For web cloud mode, set `live` and the three client config values in
`apps/admin/.env.example` locally. For iOS cloud mode, download its
`GoogleService-Info.plist`, place it in `apps/ios/App/`, and regenerate the
Xcode project. Do not commit live config, user credentials or service keys.
Both clients require an explicit backend choice and do not connect to other projects.

Cloud testing needs Firestore, the checked-in rules, Email/Password Authentication
and provisioned development test users with role documents. No client can create
memberships or edit roles. No application hosting or customer accounts are needed.

## Data contract

- `members/{uid}` contains a server-provisioned `role`: `driver` or `admin`.
- `activeShifts/{uid}` is the only active shift pointer per driver. The shift and
  pointer are created atomically. Closing updates the shift and deletes the pointer
  atomically. Operations require server acknowledgment and do not queue offline.
- `shifts/{id}` immutable opening fields: `driverId`, `plate` (7–8 digits),
  `startKm` (integer 0–9,999,999), `startNote` (at most 500 chars), `openedAt`
  (server timestamp). Status starts `open`; closing is a one-way transition
  to `closed` and adds `endKm` (at least start), `endNote` and `closedAt`.
  Drivers can read only their own records. Administrators can view the latest 100
  shifts but cannot edit them. Clients cannot delete shift records.
- Times reflect when the server recorded the action. Historical event times,
  explicit correction history, multiple organizations, service events, images and
  email are not implemented and must not be inferred from this increment.

## Service events

A signed-in driver opens **אירועי שירות** from the iPhone shift screen, whether or
not a shift is open. Build and run with the same emulator scheme. Enter a plate,
service type (garage, wash, tires, fuel device, other), place (free text) and
optional note. **רישום הגעה** creates the event. For a vehicle left in service,
record handover, pickup, then departure separately. For a visit without a
handover, record departure directly. The administrator sees the separate
**אירועי שירות** section in `/shifts`, alongside normal shift history.

In `serviceEvents/{id}`, the server confirms `driverId`, `plate`, `kind`,
`place`, `note`, `stage` and `arrivedAt` at creation. A valid transition
adds exactly one server timestamp (`handedOverAt`, `pickedUpAt` or
`departedAt`); previously saved fields cannot be changed. No shift link,
photos, presets, retrospective timestamps, edits or email delivery are part of
this increment. Admins can view recent events but cannot mutate them. Drivers
can only access and advance their own events. Neither can delete these records.

If the already-running local emulator hasn't picked up the edited rules, use
an isolated test instance rather than clearing your current emulator data.
From the repository root, after `npm ci` in `apps/admin`:

```sh
bash infra/firebase/test-service-events.sh
```

The test uses loopback ports 19099 and 18080, a separate demo project and new
disposable synthetic identities; it does not touch the everyday demo or cloud.
