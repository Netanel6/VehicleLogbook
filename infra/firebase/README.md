# VehicleLogbook Firebase

Run local Auth, Firestore and Storage with a demo project (Firebase CLI and Java 21+):

```sh
(cd apps/admin && npm ci)
firebase emulators:exec --project demo-vehiclelogbook --only auth,firestore "node apps/admin/scripts/test-vehicle-firebase.mjs"
firebase emulators:start --project demo-vehiclelogbook --only auth,firestore,storage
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
  explicit correction history, multiple organizations and email are not implemented and must not be inferred from this increment.

The admin shift workspace observes all open shifts independently of the 100 most
recent closures. Open shifts are grouped by exact plate and concurrent records
are flagged rather than hidden. History dates use Israel local time.
The iOS app asks a signed-in driver for a display name only when a server read
confirms that `driverProfiles/<UID>` does not exist. A driver may get and create
only their own profile with a single `displayName` field (1–100 characters).
Administrators can read individual profiles, and names appear live on both
open and closed shifts linked to the same UID, including existing records.
Clients cannot list, edit, or delete profiles. Auth retains the email-to-UID
mapping; Firestore does not duplicate email or store roles in profiles.
The workspace displays a short identifier if no name can be read.

Shift distance is derived from the difference between stored odometer readings;
it is not a separate stored value and is left blank for open shifts. The admin
shows distance per closed shift and a sum for the currently filtered, loaded
history. Shift distance is a separate numeric column in the iOS shift workbook
and admin vehicle-history Excel and CSV exports. Event rows leave it blank.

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
`departedAt`). A driver can provide an optional `arrivalKm` when arriving and
an optional `departureKm` when departing. If both readings exist, departure
must equal or exceed arrival. The owning driver may correct the type, place,
note and these readings (departure only after closing), without altering the
driver, plate, stage, timestamps or photo references. Older records do not
need migration. Admins can view but cannot edit; neither role can delete.

If the already-running local emulator hasn't picked up the edited rules, use
an isolated test instance rather than clearing your current emulator data.
From the repository root, after `npm ci` in `apps/admin`:

```sh
bash infra/firebase/test-service-events.sh
```

The test uses loopback ports 19099 and 18080, a separate demo project and new
disposable synthetic identities; it does not touch the everyday demo or cloud.


### Optional service photos

The driver can take up to one optional JPEG photo per side when recording arrival.
The event is saved to Firestore first. Each photo is then uploaded independently;
a failed photo can be retried from the form while it remains open, without
recreating the event. A valid event can always be recorded without photos.

The emulator app uses `127.0.0.1:9199` and the synthetic bucket
`demo-vehiclelogbook.appspot.com`. Start the Storage emulator together with Auth
and Firestore, then run the `VehicleLogbook-Emulator` simulator scheme.
An already-running Auth/Firestore-only setup will not accept photo uploads.
Preserve your emulator data when restarting; the isolated test below does not
restart the everyday emulator:

```sh
bash infra/firebase/test-service-photos.sh
```

Rules require the authenticated driver UID to match both the path and the actual
owner in `serviceEvents/{eventID}`. Objects are written to fixed keys
`serviceEventPhotos/{driverUID}/{eventID}/{front|right|rear|left}.jpg`.
Each object must be declared as JPEG and be 4 bytes to 8 MiB; the client additionally
checks the JPEG signature. Replacing a photo uses the same key. Reads are by
authenticated exact object reference for the event owner and authorized admins;
client listing and deletion are denied, and admins cannot upload or modify photos.
The admin service list displays one thumbnail for visible events that have photos.
Opening the gallery loads the chosen side using the authenticated Storage SDK.
Neither client generates or exposes download URLs.

Cloud Storage is **not provisioned or deployed by this setup**. A future cloud
rollout needs an explicitly approved bucket in the dedicated development project,
an updated local Firebase plist with that bucket, deployed Storage rules, and the
Firebase Console's cross-service permission for Storage rules to read Firestore
ownership. For web gallery use, set
`NEXT_PUBLIC_VEHICLE_FIREBASE_STORAGE_BUCKET` to the exact dedicated bucket and
configure [Cloud Storage CORS](https://firebase.google.com/docs/storage/web/download-files#cors_configuration)
for the admin app's approved origins (do not use a wildcard). Do not substitute permissive rules, enable billing, or grant IAM
permissions as part of local development.
