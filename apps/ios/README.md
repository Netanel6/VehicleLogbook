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
It does not fall back to demo data. From the driver screen, **אירועי שירות**
opens the independent service-event flow, even without an active shift.

## Validation status
Upstream CI is not product validation.
See ../../docs/PROJECT_CONTEXT.md for current evidence.
