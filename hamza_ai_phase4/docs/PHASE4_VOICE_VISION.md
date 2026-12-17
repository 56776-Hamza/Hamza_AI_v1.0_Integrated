# Hamza AI Phase 4 — Voice and Vision

## Implemented in this source package
- Select an image from the local filesystem and send it as a base64 data URL to the configured OpenAI-compatible local model endpoint.
- Record mono 16 kHz WAV audio using the `record` Flutter plugin.
- Transcribe the WAV locally by invoking `whisper-cli` (whisper.cpp) from PATH.
- Read an assistant response aloud by invoking Piper locally and playing the generated WAV.
- Configure Whisper and Piper model paths in Settings.

## Required local tools
Install/build these tools locally; this app does not download models or executables automatically:
- `whisper-cli` from whisper.cpp, available on PATH.
- A Whisper GGML model, for example `ggml-base.bin` or `ggml-tiny.bin`.
- Piper executable available on PATH and a compatible `.onnx` voice model.
- A vision-capable llama.cpp server/model for image questions. A text-only Qwen model will not understand image payloads. The local server must support the OpenAI-compatible image URL message format.

Example Windows model folders:
```text
C:\AI\HamzaAI\models\ggml-tiny.bin
C:\AI\HamzaAI\models\en_US-lessac-medium.onnx
```
Set the exact paths in Hamza AI Settings. Executables must be installed and discoverable through PATH, or launched from a configured working environment.

## 8 GB RAM recommendation
- Keep the main language model small (around 1.5B–3B quantized as a starting point).
- Prefer Whisper tiny/base and run transcription on demand.
- Load a vision model only when needed; vision models and image tokenization can consume substantial RAM.
- Do not keep voice, vision and language models loaded simultaneously on an 8 GB machine.

## Platform status
The new recorder/player and process invocation target native desktop/mobile builds. The supplied Whisper/Piper executable workflow is designed primarily for Windows desktop. Android/iOS need native packaged runtimes or platform-specific integrations; web cannot run arbitrary local executables. This package does not claim feature parity across every platform.

## Privacy and safety
Audio is recorded locally and passed to the local Whisper executable. Images are base64-encoded and sent only to the configured model endpoint. Keep that endpoint bound to `127.0.0.1` for a single-computer private setup. Do not point it at an untrusted remote server if you expect offline privacy.

## Known limitations
- No wake-word detection or always-listening microphone mode.
- Speech transcription is push-to-talk, not streaming.
- Text-to-speech is started manually using the speaker button.
- Image analysis requires a compatible vision model/server; not all GGUF models support images.
- OCR is not automatically run on images in this phase.
- Flutter compilation and hardware testing must be performed on the target device.
