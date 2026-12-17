# Hamza AI × Skydive — Integrated Offline & Screen Assistant

This release merges Hamza AI with [Freefall](https://github.com/walidboulanouar/freefall) (open-source Skydive alternative) in one Flutter/Dart project. It includes local LLM chat via llama.cpp's OpenAI-compatible endpoint, SQLite conversation history and explicit memory, document ingestion and local retrieval, microphone recording with whisper.cpp CLI integration, Piper TTS, image attachment to a vision-capable local endpoint, a restricted local workspace agent, an optional local Stable Diffusion WebUI/Forge API client, **and Skydive screen-vision + Windows automation**:
- **Skydive Screen Companion (`SkydiveScreen`)**: Three safety-enforced modes — **Dry-run**, **Guide** (draws boxes, circles, ellipses, arrows, step badges, pen/marker ink, and answer cards on screen without acting), and **Drive** (live Win32 `SendInput` mouse & keyboard execution with double-Esc kill switch and pointer interruption detection).
- **Pure Dart/FFI Win32 Backend (`lib/skydive/win32_platform.dart`)**: Per-monitor DPI awareness, display enumeration, GDI screen capture with PNG encoding and change-gating, `SendInput` execution, and safe app/URL launching.
- **Instant Commands (`lib/skydive/instant.dart`)**: Zero-latency local grammar (`scroll down/up`, `N pages`, `next/previous tab`, `zoom in/out`, `find`, `open <app or URL>`, `press <combo>`, `type <text>`, `again` / `a little more`) executed without an LLM round-trip.
- **Multilingual Safety Gate & Heuristic Decider (`lib/skydive/safety_gate.dart`, `lib/skydive/decider.dart`)**: Blocks destructive Unix/Windows shell commands, enforces confirmation prompts on close/quit/delete/send/credential actions across 11 languages, and prevents concurrent live agents via an exclusive lock.
- **Multi-Provider Streaming (`lib/skydive/providers.dart`)**: Supports `fake:demo` (offline scripted demo), `local:` (`llama-server`), `ollama:`, `gemini:`, `openai:`, `anthropic:`, and `openrouter:` with credential redaction (`lib/skydive/redact.dart`), `StreamGuard`, and six-clock latency telemetry.

## Primary target
Windows 10/11 desktop. Linux/macOS are Flutter desktop targets subject to native plugin validation. Android/iOS require native local inference packaging and device testing. Web is not part of this codebase because current modules use native file/process APIs.

## Setup
1. Install Flutter stable and Visual Studio Build Tools with Desktop development with C++.
2. Run `flutter doctor`.
3. Extract this folder and run `flutter pub get`.
4. Start llama.cpp locally, bound to loopback:
   `llama-server -m C:\AI\Models\your-instruct-model.gguf --host 127.0.0.1 --port 8080 -c 2048 -t 4`
5. Run `flutter run -d windows`.
6. Configure the local model URL in Settings. Optional Whisper/Piper tools and vision model must be installed separately.

## 8 GB RAM guidance
Start with a 1.5B–3B Q4 GGUF model, context 2048, 4 CPU threads as an initial setting, and avoid loading voice, vision and image-generation models simultaneously. Actual settings depend on CPU, GPU, memory pressure and model architecture.

## Important limitations
- This is an integrated developer build, not a tested production installer. Flutter/Dart were not available in the build environment, so compilation and device execution could not be verified here.
- Document retrieval currently uses local keyword matching, not a vector embedding index. Scanned-PDF OCR is not included.
- Whisper and Piper are external local executables; paths and compatible model files must be installed by the user.
- Image attachment requires a vision-capable local model/server. Text-only models cannot analyze images.
- Image generation requires a separately installed local AUTOMATIC1111/Forge server with API enabled and compatible model weights.
- The agent is deliberately limited to an isolated workspace and a small read-only command allowlist. It does not execute arbitrary AI-generated shell commands or control the desktop.
- No cloud AI APIs are configured. All configured model endpoints should remain on `127.0.0.1` for offline operation.

See `docs/` for architecture, phases and release gates.
