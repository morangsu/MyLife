# MyLife · 生活管理 App

Flutter 本地优先生活管理应用：记账、信用卡、预算、待办、日记、健康、订阅、保险、发票、OCR 票据识别、语义搜索、加密备份/云同步与 AI 助手。

当前版本：**v1.0.0** · Android arm64 APK · MIT License

## Quick start

```bash
cd MyLife
flutter pub get
flutter run
flutter test --no-pub --concurrency=1 --timeout 120s
dart analyze lib test tool
flutter build apk --release --target-platform android-arm64
```

## Docs

- [Architecture](docs/ARCHITECTURE.md)
- [Testing](docs/TESTING.md)
- [Release](docs/RELEASE.md)
- [Known limitations](docs/LIMITATIONS.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security policy](SECURITY.md)
- [Archived project record](docs/PROJECT_RECORD.md)

## Engineering status

- Static analysis: `dart analyze lib test tool` — 0 error / 0 warning.
- Tests: 307 automated tests passing locally and in CI.
- CI: Windows GitHub Actions on pushes to `main`/`pending`; analyze + tests + debug arm64 APK artifact.
- Release: tag `vX.Y.Z` triggers signed arm64 APK build and GitHub Release update via workflow; release notes come from CHANGELOG.md.
- Diagnostics: in-memory ring buffer with token redaction, Flutter/Platform error hooks, About page viewer/copy.
- Localization: UI and user-visible data errors support Chinese/English; domain catalogs and AI prompts remain Chinese.

## Privacy and security

- Local-first by default; AI and cloud sync are opt-in.
- Credentials live in platform secure storage; cloud uploads and backups are encrypted before upload.
- Report vulnerabilities privately per [SECURITY.md](SECURITY.md).

## License

Code is MIT licensed; third-party models/libraries are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
