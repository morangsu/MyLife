# Architecture

MyLife is a feature-first Flutter application with local-first storage and optional encrypted cloud sync.

## Structure

- `lib/app/`: application bootstrap, shell, routing (`go_router`), app scope/services, error/diagnostics wiring.
- `lib/core/`: shared primitives (`Money`, `Clock`, database, theme, localization, diagnostics, security helpers).
- `lib/features/<feature>/`:
  - `data/`: repositories, Drift queries, sync/backup adapters, AI/OCR/semantic services.
  - `domain/`: models, parsers, catalogs, validation rules.
  - `presentation/`: pages and widgets; large pages are split into `*_actions.dart`, `*_sections.dart`, `*_parts.dart` or `*_body.dart` parts.
- `test/`: unit and widget regression tests; `tool/` holds benchmarks and live/mock evaluation scripts.

## Key boundaries

- Controllers/pages use `AppServices` (database, clock, stores) and repositories; data mutations flow through repositories/services.
- AI writes are restricted by `tools_registry.dart` allowlist, executed transactionally with audit rows, and can be rolled back.
- Backup/cloud paths encrypt before upload; sync uses incremental item ops and media blobs with app-generated sync keys.
- UI strings go through `AppStrings.tr`; data/service messages use `AppStrings.trData`; domain catalogs and AI system/tool prompts intentionally remain Chinese.
- Diagnostics (`lib/core/app_diagnostics.dart`) keeps the latest 500 events in memory and redacts common token shapes; it is exposed in About for feedback.

## Persistence and migrations

- Drift database schema is versioned; migrations are tested in `test/` and must remain backward compatible.
- Local DB encryption uses SQLCipher; backup format uses Argon2id + AES-256-GCM (v3), with legacy decrypt compatibility.

## Platform

Android is the current release target (arm64 APK). Other Flutter platforms are not part of the current release workflow.

Toolchain: AGP 9.5.3, Kotlin 2.5.0, Gradle 9.9.4, `compileSdk = 37` (flutter_local_notifications 23 requires API 37); CI/release use JDK 21.
