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
and open `/shifts`. Add the Xcode scheme launch argument `--firebase-emulator`
for the iOS simulator. Do not reuse real credentials or records.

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
