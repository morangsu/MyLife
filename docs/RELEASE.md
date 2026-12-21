# Release

## Versioning

- Version tags use `vX.Y.Z` and must match `pubspec.yaml` version.
- Keep `CHANGELOG.md` updated; GitHub Release notes are sourced from it.
- `pending` is the integration branch. Upload/push changes to `pending` first; open a PR to `main` after CI is green.

## Automated release workflow

Pushing a tag `v*` runs `.github/workflows/release.yml`:
1. `flutter pub get`, `dart analyze lib test tool`, and full tests.
2. Decode Android signing material from repository secrets and write ignored signing files.
3. Build `app-release.apk` for `android-arm64`.
4. Create/update the GitHub Release with `CHANGELOG.md` and upload `MyLife-<tag>-android-arm64.apk`.

The workflow uses JDK 21 (`actions/setup-java` temurin 21): AGP lint `lintVitalAnalyzeRelease` uses JDK 21 APIs such as `List.removeLast()` and crashes on JDK 17.

Required GitHub Actions secrets:
- `ANDROID_KEYSTORE_BASE64` — base64 of the release keystore (`.jks`).
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Never commit `android/key.properties`, keystores, `.local/`, tokens, or backup passphrases.

## Manual fallback

```bash
flutter build apk --release --target-platform android-arm64
```

Upload the APK to the Release matching the tag; keep release notes aligned with `CHANGELOG.md`. The current `v1.0.0` release was produced manually before the automated workflow existed; future releases should use the workflow.
