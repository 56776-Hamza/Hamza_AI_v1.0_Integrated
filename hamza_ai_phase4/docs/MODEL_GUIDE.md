# Model guide for 8 GB RAM / 256 GB storage

## Start here
Use a small 1B–2B instruct model in GGUF Q4_K_M with llama.cpp. Qwen3 1.7B Q4_K_M is a
reasonable candidate; its GGUF file is about 1.28 GB in one published quantization. Actual
runtime memory is higher because weights are not the only allocation: context/KV cache,
compute buffers, application and Windows all consume RAM.

## Settings to start with
- Context: 2048 tokens initially; try 4096 only if memory remains available.
- CPU threads: leave automatic initially, then benchmark.
- GPU offload: keep disabled/automatic until GPU and VRAM are identified.
- Run one model at a time; close other memory-heavy applications.
- Keep at least 20–30 GB free disk space for model updates, temporary files and Windows.

## Important
A model's file size is not its full runtime memory requirement. Test on the actual machine.
Do not download several models until the existing Qwen file has been identified. Check model
license and provenance before redistribution or packaging.
