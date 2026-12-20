# Known limitations

- Platform: Android arm64 is the only published target; iOS/desktop/web are not released.
- Real receipt photo OCR accuracy has not been systematically benchmarked.
- WorkManager periodic catch-up under real-device battery optimization still needs a long-running natural-period validation.
- Gitee live token reconnection and GitHub Actions billing/signing workflow secrets require manual setup.
- Release keystore backup is an operational requirement and must be kept outside the repository.
- Observability is local-only (diagnostics ring buffer + background sync summary); no crash reporting, telemetry, or metrics backend.
- Coverage thresholds and emulator integration tests are not yet enforced in CI.
- Documentation splits are new; README status/round notes are archived in `docs/PROJECT_RECORD.md`.
