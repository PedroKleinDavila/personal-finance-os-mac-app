# personal-finance-os-mac-app

Active MVP repository for Personal Finance OS.

## Status
- SwiftUI macOS app lifecycle is implemented in the Swift Package executable target.
- The app is local-first and does not require backend/Open Finance runtime for MVP usage.
- Core screens are navigable through a desktop sidebar: dashboard, accounts, imports, transactions, budgets, forecast, and settings.
- Full `.xcodeproj` materialization remains pending an environment with complete Xcode.

## Stack
- Swift 6.3
- SwiftUI
- macOS 14+
- SQLite via `SQLite3`

## Commands
- `swift build`
- `swift run`

## Product Surface
- Manual account create/edit/archive/merge.
- Explicit selected-account workflow for imports and manual transactions.
- OFX import from pasted content or selected file.
- CSV import from pasted content or selected file with delimiter/date/description/amount mapping.
- Deterministic transaction fingerprints for deduplication.
- Import session/file provenance shown in the UI.
- Manual transaction creation and category correction.
- Category rules, monthly budgets, planned-vs-actual reporting.
- Local cash-flow projection and daily allowance snapshots.

## Persistence
- Local database path: `~/.pfo/local-store.sqlite`.
- Snapshot table keeps simple app reload semantics.
- Typed SQLite tables mirror accounts, import sessions, imported files, transactions, category rules, and budgets.

## Boundaries
- Backend and Open Finance integrations are parked outside the MVP path.
- Mobile is not part of the current execution scope.
