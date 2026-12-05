# Architecture
App owns composition, navigation and settings. CatalogView owns presentation and a
MainActor Observable model. State is idle/loading/loaded/failed; loaded may be empty.
The model receives a repository, exposes read-only state, and propagates cancellation
as idle. No global service locator and no credentials in views.

StarterCore is a local Swift package containing the sample model and repository contract.
Demo and URLSession adapters implement the same contract. Data flows repository -> model
-> view; user actions call model methods. Navigation uses typed Hashable values.

As real features arrive, move App files into feature directories. Add use cases only for
actual orchestration. Do not reproduce Android-specific frameworks in Swift.

Native fonts support Dynamic Type; semantic colors follow appearance; leading alignment
follows layout direction. Hebrew localization, full RTL/device testing, auth, offline
write queues, camera/OCR, upload handling and UI automation are not implemented yet.

Test strategy: core contract unit tests, simulator compile in CI, then add model and UI
behavior tests as product workflows are implemented. CI runner/tool versions should be
pinned after the first successful build establishes a verified baseline.
