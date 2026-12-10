# VehicleLogbook

Reusable SwiftUI starter inspired by Netanel6/AndroidStarter and Netanel6/WebStarter.
Native iOS 17+, Swift Observation, NavigationStack, async/await, injected repositories,
removable offline catalog, appearance settings and macOS CI.

## Run on a Mac
Install Xcode 15+ and select its command-line tools. Install XcodeGen:

```sh
brew install xcodegen
xcodegen generate
open VehicleLogbook.xcodeproj
```

For local Firebase, run the emulators and choose **VehicleLogbook-Emulator** with
an installed iPhone simulator, then Run. The emulator configuration stays enabled
when reopening this build from the simulator Home Screen. The **VehicleLogbook**
scheme remains available for the dedicated development Firebase project.
Use a normally signed simulator Run so Firebase Auth can persist its login in
the system Keychain. A build-only CI invocation with `CODE_SIGNING_ALLOWED=NO`
should not be installed to test signing in. VehicleLogbook does not store passwords.
For a physical iPhone, set your development team and a unique bundle identifier.
No signing account is required for the simulator. Use the local emulator or dedicated
Firebase development configuration described in [Firebase setup](../../infra/firebase/README.md).

## Validate
```sh
swift test
xcodegen generate
xcodebuild -project VehicleLogbook.xcodeproj -scheme VehicleLogbook -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Adopt
Copy the folder excluding .git, .build and generated Xcode projects. Change the name,
scheme and bundle identifier in project.yml; regenerate the project. Update CI's project
and scheme arguments. Replace the catalog feature and this README's product description.
Initialize a new Git repository. There is no automatic rename script in this version.

DemoCatalogRepository is wired in StarterApp. To use HTTP, inject RemoteCatalogRepository
with a complete HTTPS endpoint returning an array of {id,title,summary}. Errors never
silently become demo results. There is no production backend or authentication configured.

The app opens the driver shift flow, with Firebase Auth and Firestore behind a repository.
It does not fall back to demo data. The driver home shows the current shift above
the service and history shortcuts. The native tab bar keeps home, service, history and
settings reachable. Opening or ending a shift shows a focused sheet; tapping the active
shift still opens the history. The live elapsed time uses its acknowledged opening timestamp
and does not require polling. Previous/active shift details reflect the signed-in driver;
the app never invents vehicle information. The history overview summarizes completed
time and recorded distance for the selected period. Excel exports all already-loaded
shifts, regardless of the view filter.
After sign-in or session restore, a driver without a saved display name is asked
to set it once. The driver home greets named users using Israel local time; the
same name appears beside their shifts in the admin. Profile reads do not rely on
a device-local flag or copy the login email to Firestore.

The independent service-event flow is available even without an active shift. Open
**היסטוריית טיפולים** there to review or export completed service events for the signed-in driver.

Open **היסטוריית המשמרות שלי** and choose **ייצוא לאקסל** to share or save an
`.xlsx` file of the loaded shifts. Both Excel exports use Israel local time
(`Asia/Jerusalem`), including the offset applicable on each historical date.
Closed shifts show the difference between the closing and opening odometer
readings in the app and in Excel. The app previews the difference as the driver
enters a valid closing reading. The app does not send the exported file automatically.

## Work hours and reminders

Open **הגדרות → שעות עבודה** to control local shift reminders. Its notification
preview is illustrative and does not schedule an alert. The app
requests iOS notification permission only when enabled. Debug builds default to
8 minutes and allow 1–24 minutes; Release defaults to 8 hours and allows 1–24 hours.
The two build types use separate settings. Snooze defaults to 15 minutes and is
configurable. Press and hold an iOS notification for **דחה** and **בטל תזכורת**.
Closing the shift on this device cancels the reminder. The alert and its buttons
only affect local notifications, not Firebase. No FCM, APNs key, or server job
is configured. iOS Focus and notification settings still apply.

## License plate entry

The camera icon is available in the **open shift** and **new service event**
plate fields. It opens a live scanner. Frame one plate inside the guide; when
one number is stable, the scanner closes automatically and fills the focused
field with digits only. Correct the number in the form if needed. Opening the
scanner or scanning a number does not save the form. Manual typing remains
available when live scanning is unsupported, camera permission is denied, or no
number can be read. The scanner does not capture, save, or upload photos.
Closing a shift or editing an existing service event does not change its vehicle.

For a device smoke test, try both forms on a supported iPhone with disposable
data. Verify that scanning needs no shutter or confirmation tap, fills digits
without spaces, and leaves the keyboard focused on the plate. Cover 7- and
8-digit plates, competing numbers, low light, and manual fallback. Verify that
only the separate form action saves a record.

## Keyboard behavior

Driver and service forms use SwiftUI focus. Use **סיום** above the keyboard (also
for number pads), tap an empty area of the page or the header, or drag the scroll
view down to dismiss. **Next** moves from email to password and from the service
location to notes. Dismissal and Return never silently submit a form; multiline
notes retain their newline key.

## Read and retry behavior

The app bounds waits for shift writes, history loads and service milestone writes.
After a shift write is unconfirmed, refresh before retrying; the Firebase active-shift
transaction remains the source of truth. A confirmed shift change invalidates the
loaded history, so returning to that tab refreshes it once without polling.

The vehicle driver home, shift history and service events show the navigation
bar refresh action only after a server failure. There is no pull-to-refresh
in those screens. Confirmed service writes read back the affected event only;
if the read fails, the form preserves the prior list and offers a manual retry.
Treatment previews load on demand and share a bounded, short-lived memory cache
with the gallery. Identical requests share one read. Uploads invalidate affected
entries and signing out clears the cache; failures are never cached. The first
uncached preview still checks the four legacy photo slots. No images persist on
disk or use public links.

## Validation status
Upstream CI is not product validation.
See ../../docs/PROJECT_CONTEXT.md for current evidence.


Recording a service arrival and uploading its optional photos are separate steps.
The confirmed event appears without waiting for photos. If an upload cannot be
confirmed, the user can retry the remaining sides while the screen is open;
retrying reuses the same event and photo slot. If arrival itself is not confirmed,
refresh or retry the same draft rather than starting another event. Draft identity
is retained only while the screen is open. Leaving before confirmation requires
acknowledging that the event may already be saved.
