# Phase 7 — Platform and release plan

## Current v1.0 scope
- Windows desktop: primary target for the local inference server, SQLite, documents, voice commands, workspace agent and optional local image API.
- Linux/macOS: Flutter desktop target; verify plugin support and package native dependencies per OS.
- Android/iOS: Flutter UI and SQLite are portable, but local model inference, file access, audio permissions and model memory need native integration and device testing. Do not assume the Windows llama-server executable works on mobile.
- Web: not included in this desktop package. The current code uses `dart:io`, native process execution and desktop SQLite FFI; a web edition needs separate browser-safe storage, model runtime and capability boundaries.

## Release gates before calling it production-ready
1. Run `flutter pub get` and `flutter analyze` on a supported Windows development machine.
2. Run tests for database migrations, document ingestion, workspace path traversal and local API errors.
3. Test offline with Wi-Fi disabled and verify all endpoints use loopback.
4. Add a signed Windows installer and dependency/license notices.
5. Test on real Android/iOS hardware before publishing mobile builds.
6. Add backup/export, crash recovery, accessibility and privacy review.
