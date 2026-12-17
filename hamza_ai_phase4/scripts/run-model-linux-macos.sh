#!/usr/bin/env bash
# Update MODEL_PATH to the location of your GGUF model.
MODEL_PATH="$HOME/AI/Models/your-instruct-model.gguf"
llama-server -m "$MODEL_PATH" --host 127.0.0.1 --port 8080 -c 4096
