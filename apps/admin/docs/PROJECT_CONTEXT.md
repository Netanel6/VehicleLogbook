# Vehicle Logbook Admin project context

The `/shifts` route connects to Firebase Authentication and Firestore. A provisioned
administrator can view recent shifts and service events but cannot edit or delete them.
The vehicle history search uses an exact normalized seven- or eight-digit plate across
both Firestore collections. It is independent of the dashboard's latest 100 records and
shows recorded shift starts/ends and service milestones newest first. The dashboard
separates recent shifts, recent service events, and full vehicle history into
distinct views. Recent-list filters apply only to the currently loaded window.
Admins can download a CSV of the server-confirmed timeline for the selected plate.
The browser creates the file locally; it is not stored or sent by the app. Firebase
configuration is explicit; the product does not fall back to demo data. The inherited
catalog is an independent starter demonstration.

See [monorepo context](../../../docs/PROJECT_CONTEXT.md) and the
[Firebase setup](../../../infra/firebase/README.md).
