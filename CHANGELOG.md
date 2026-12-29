# Changelog

All notable changes to MyLife are documented here. Release tags use `vX.Y.Z` and GitHub Release notes are generated from this file.

## [Unreleased]

### Changed
- CI 稳定性：Gradle 仓库顺序按环境切换（CI 用官方源优先，本机镜像优先）；CI/Release 构建步骤增加最多 3 次自动重试，规避镜像 502 导致的 classpath 解析失败。

### Changed
- Upgraded Flutter/Dart dependencies: `archive` 4.8.3, `workmanager` 0.10.11, `cupertino_icons` 2.0.0, `flutter_local_notifications` 23.2.0.
- Upgraded Android toolchain: AGP 9.5.3, Kotlin 2.5.0, Gradle 9.9.4; `compileSdk` raised to 37 (required by flutter_local_notifications 23).
- Upgraded GitHub Actions: checkout v7, setup-java v6, upload-artifact v7 (CI and Release workflows).
- Verified locally: analyze clean, 307 tests pass, signed release arm64 APK builds (102.5 MB).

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

