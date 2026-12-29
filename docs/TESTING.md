# Testing

## Automated checks

```bash
flutter pub get
dart analyze lib test tool
flutter test --no-pub --concurrency=1 --timeout 120s
```

- Current suite: **307 tests** (305 before diagnostics tests), all passing locally and on CI.
- CI runs on Windows for pushes to `main`/`pending` and requires analyze + tests; CI also builds a debug arm64 APK artifact.
- Gradle repository order is environment-aware (`CI=true` → official Google/Maven Central first, mirrors as fallback); build steps retry up to 3 times to absorb mirror 502s.
- Coverage report is not yet enforced; recommended next step: `flutter test --coverage` with thresholds on backup/sync/crypto/AI-audit paths.

## Manual / device verification checklist

- Real receipt photo OCR accuracy and share-intent entry.
- WorkManager periodic catch-up under real Android battery optimization.
- Gitee live token sync and GitHub/WebDAV conflict/restore scenarios.
- Release signing APK installation/upgrade and keystore backup.
- Accessibility, large text, dark theme, and tablet/responsive layouts.

