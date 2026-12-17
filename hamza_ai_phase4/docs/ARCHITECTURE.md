# Hamza AI target architecture

## Product constraints
- Offline-first: inference and user data remain on-device.
- No cloud LLM API dependency.
- Cross-platform UI does not imply identical inference capability on every device.
- Desktop is the first full-featured target; mobile gets model-size-aware native inference.
- Web is a companion UI, not the unrestricted local-computer agent.

## Components
1. Flutter presentation: chat, model manager, conversation history, document library, settings.
2. Application core: session lifecycle, prompt assembly, cancellation, model routing, permission checks.
3. Inference adapter: llama.cpp GGUF runtime; future adapters for platform-native builds.
4. Memory: SQLite conversation store; user-approved facts; retention and delete controls.
5. RAG: local document ingestion, chunking, embeddings, vector retrieval, citations to source pages.
6. Multimodal: whisper.cpp STT; local TTS; vision-capable GGUF models; separate diffusion pipeline for images.
7. Tools: file search, controlled file operations, calculator, code workspace, optional browser automation.
8. Security: allowlisted tools, per-action consent, sandboxed working directory, audit log, secret storage.

## Desktop inference
Run `llama-server` bound to 127.0.0.1. The Flutter app calls its OpenAI-compatible chat endpoint.
Never bind to 0.0.0.0 unless the user deliberately configures authenticated network access.

## Mobile inference
Bundle or download a compatible quantized model with user consent, then call llama.cpp through
a native plugin/FFI layer. Check available memory, thermal limits, battery, architecture and
model license before enabling a model. Do not assume a desktop GGUF will fit a phone.

## Agent safety boundary
The model proposes structured tool calls; the deterministic application validates schema,
path scope, command allowlist, user consent and sandbox constraints. Never pipe raw model output
directly into a shell. Require confirmation for destructive, network, installation, credential,
or external side-effect actions.

## Phase 2 SQLite schema
- `conversations`: id, title, created_at, updated_at, archived.
- `messages`: id, conversation_id, role, content, created_at; foreign key cascade on delete.
- `memories`: id, content, category, created_at, updated_at.

Database file: application-support/HamzaAI/data/hamza_ai.db. Desktop Windows/Linux use
`sqflite_common_ffi`; Android/iOS/macOS use `sqflite`. The application enables foreign keys
and WAL mode. SQL values are parameterized through the sqflite query helpers.

Memories are explicitly user-entered. They are included as contextual system content in
requests to the local inference endpoint. They are not automatically inferred or uploaded.
