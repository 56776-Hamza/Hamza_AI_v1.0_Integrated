# Phase 5 — Safe local agent

The v1.0 starter includes an isolated workspace under the app support directory. It can list, read and write files only inside that workspace, with path traversal checks and a 1 MB read limit. It also exposes a strict allowlist of read-only version checks (Python, Git, Flutter). It does not pass model-generated strings to a shell.

A full autonomous computer-use agent is intentionally not enabled: it requires a separate permission broker, per-action approval, process sandboxing and an audit log. These controls should be implemented before adding arbitrary commands or desktop control.
