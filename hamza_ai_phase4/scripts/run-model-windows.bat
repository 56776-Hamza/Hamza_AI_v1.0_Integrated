@echo off
REM For an 8 GB RAM PC, start with a small 1B-2B Q4 GGUF model.
REM Update MODEL_PATH to your existing compatible GGUF model.
set MODEL_PATH=C:\AI\Models\your-instruct-model.gguf
llama-server.exe -m "%MODEL_PATH%" --host 127.0.0.1 --port 8080 -c 2048 -t 4
pause
