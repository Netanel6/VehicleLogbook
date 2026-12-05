# Vehicle Logbook Admin project context

The `/shifts` route connects to Firebase Authentication and Firestore. A provisioned
administrator can view recent shifts and service events but cannot edit or delete them. Firebase
configuration is explicit; the product does not fall back to demo data. The inherited
catalog is an independent starter demonstration.

See [monorepo context](../../../docs/PROJECT_CONTEXT.md) and the
[Firebase setup](../../../infra/firebase/README.md).
