# Optional Firebase integration
The generic starter has no Firebase dependency and works offline.
For a product, add the official firebase-ios-sdk Swift package to project.yml and select
only required products (FirebaseAuth, FirebaseFirestore, FirebaseStorage).
Add the product's GoogleService-Info.plist locally, include it in the generated app target,
and configure Firebase once at app startup before constructing adapters.

Implement product repositories behind protocols and inject them at the composition root.
Do not embed Admin SDK credentials or email provider secrets in the app. Authorization
must be enforced by Firestore/Storage rules and server code, not UI visibility.
Keep development and production projects separate. Test rules with emulators.

Auth, Firestore, uploads, functions, security rules and production configuration are
integration work, not completed capabilities of this starter.
