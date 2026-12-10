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
follows layout direction. Product forms have Hebrew copy and RTL layout. Full device
coverage, offline write queues and UI automation are not implemented yet.

Test strategy: core contract unit tests, simulator compile in CI, then add model and UI
behavior tests as product workflows are implemented. CI runner/tool versions should be
pinned after the first successful build establishes a verified baseline.

## Live plate scanning

`App/Capture/LiveTextScanner.swift` adapts native VisionKit live text scanning.
It exposes visible text and bounds, and is not coupled to plates or forms.
The center guide limits the scan area. StarterCore recognizes a single
candidate, including nearby digit groups in one row, and rejects competing
numbers. The field returns from scanning when the candidate stabilizes,
fills normalized digits, and restores focus so the driver can edit immediately.
The existing manual validation and separate form submission still apply.
No still image is captured, persisted or uploaded. `PhotoCamera.swift` remains
the separate still-capture adapter for optional service photos.
