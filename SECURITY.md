# Security Policy

## Reporting a vulnerability

Please report security issues privately via GitHub Security Advisories ("Report a vulnerability" on the repository Security tab), not in a public issue. Do not include API keys, sync tokens, backup passphrases, device identifiers, or database contents in reports.

## Supported versions

Only the latest published release and the current `main`/`pending` branches receive security fixes.

## Security model

- Local-first: data stays on device unless the user enables AI or cloud sync.
- AI and cloud credentials are stored in the platform secure storage, not in the repository.
- Cloud uploads are encrypted before upload with an app-generated sync key (HKDF-SHA256 + AES-256-GCM).
- Local database encryption uses SQLCipher when enabled; backup exports use Argon2id + AES-256-GCM.
- AI write actions are restricted by a tool allowlist and audited; destructive/account actions are never exposed to AI.

