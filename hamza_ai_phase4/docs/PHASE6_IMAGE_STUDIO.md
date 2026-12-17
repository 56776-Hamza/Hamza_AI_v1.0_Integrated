# Phase 6 — Local image studio

The app includes an optional client for a locally running AUTOMATIC1111/Forge-compatible Stable Diffusion API (`/sdapi/v1/txt2img`). Start that service locally with API access enabled, then use `http://127.0.0.1:7860` in the app. The generated PNG is stored in the HamzaAI application-support folder.

This client does not install model weights or start the image backend. Image generation on an 8 GB RAM machine may be extremely slow or unavailable without a supported GPU; use small image dimensions and low step counts.
