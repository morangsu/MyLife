# Changelog

All notable changes to MyLife are documented here. Release tags use `vX.Y.Z` and GitHub Release notes are generated from this file.

## [Unreleased]

## [1.0.1] - 2026-12-21

### Added
- In-app diagnostics ring buffer (`AppDiagnostics`) with Flutter/Platform error hooks and token redaction; About page diagnostics viewer/copy.
- Diagnostics tests.
- Dependabot configuration and SECURITY.md.
- Automated release workflow for tag-triggered signed arm64 APK publishing.

### Changed
- CI now runs on `pending` and `main`, and builds/uploads a debug arm64 APK artifact.
- Docs split into README, architecture, testing, release, limitations, and archived project record.
- Intercept broad app bootstrap/background-sync failures into diagnostics.
- About page version now reads 1.0.1.

### Fixed
- CI test timeout on Windows runners and flaky PDF progress widget test.
- Removed accidental `.local/state` tracking and added `.local/` to `.gitignore`.

## [1.0.0] - 2026-12-20

- First public release with ledger, credit cards, budgets, recurring payments, payback, to-do, journal, health, subscriptions, insurance, invoices, OCR, semantic search, encrypted backup/sync, SQLCipher, AI assistant with audit/rollback, and bilingual UI support.

