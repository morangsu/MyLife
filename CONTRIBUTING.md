# Contributing

## Branch workflow

1. All development and uploads go to the `pending` branch first. Do not push directly to `main`.
2. CI runs on pushes to `pending` and `main`; a `pending` push must pass analyze + tests + debug APK build before opening a PR.
3. Open a pull request from `pending` to `main`; `main` is protected and requires the CI `test` check.
4. Merge to `main` only after CI is green; release from `main` with a version tag.

## Version and release management

- Version is managed by git tags (`vX.Y.Z`) plus GitHub Release notes.
- Update `pubspec.yaml` version and `CHANGELOG.md` before tagging.
- Tag `vX.Y.Z` triggers `.github/workflows/release.yml`, which builds the signed arm64 APK and updates the GitHub Release.
- Never commit keystores, `android/key.properties`, `.env`, tokens, or `.local/` state.

## Local checks

```bash
flutter pub get
dart analyze lib test tool
flutter test --no-pub --concurrency=1 --timeout 120s
flutter build apk --release --target-platform android-arm64
```

Keep user-visible strings localized through `AppStrings` / `AppStrings.trData`; keep secrets out of diagnostics and logs.

