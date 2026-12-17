import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Result of probing a locally running LLM endpoint (`llama-server`, Ollama, or LM Studio).
class DetectedLocalServer {
  const DetectedLocalServer({
    required this.baseUrl,
    required this.model,
    required this.backendName,
    required this.availableModels,
    this.isOllama = false,
  });

  final String baseUrl;
  final String model;
  final String backendName;
  final List<String> availableModels;
  final bool isOllama;
}

class LocalModelDiscovery {
  static bool isOllamaUrl(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final loopback = host == '127.0.0.1' || host == 'localhost' || host == '::1';
    return loopback && uri.port == 11434;
  }

  /// Probes `/v1/models` on an OpenAI-compatible server (`llama-server`, LM Studio, vLLM).
  static Future<DetectedLocalServer?> probeOpenAiCompatible(
    String baseUrl, {
    String backendName = 'llama-server',
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (clean.isEmpty) return null;
    try {
      final resp = await http.get(Uri.parse('$clean/v1/models')).timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        final data = decoded is Map ? (decoded['data'] as List<dynamic>? ?? const []) : const [];
        final models = data
            .map((e) => (e is Map ? e['id']?.toString() : null) ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
        return DetectedLocalServer(
          baseUrl: clean,
          model: models.isNotEmpty ? models.first : 'local-model',
          backendName: backendName,
          availableModels: models,
          isOllama: isOllamaUrl(clean),
        );
      }
    } catch (_) {}
    return null;
  }

  /// Probes Ollama's local `/api/tags` endpoint on `127.0.0.1:11434`.
  static Future<DetectedLocalServer?> probeOllama({
    String baseUrl = 'http://127.0.0.1:11434',
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/$'), '');
    try {
      final resp = await http.get(Uri.parse('$clean/api/tags')).timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        final rawModels = decoded is Map ? (decoded['models'] as List<dynamic>? ?? const []) : const [];
        final models = rawModels
            .map((e) => (e is Map ? e['name']?.toString() : null) ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
        if (models.isNotEmpty) {
          return DetectedLocalServer(
            baseUrl: clean,
            model: models.first,
            backendName: 'Ollama',
            availableModels: models,
            isOllama: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Attempts to start `ollama serve` in the background if `ollama.exe` is installed on Windows.
  static Future<bool> tryStartOllamaIfInstalled() async {
    if (!Platform.isWindows) return false;
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final candidates = [
      if (localAppData.isNotEmpty) '$localAppData\\Programs\\Ollama\\ollama.exe',
      'ollama.exe',
    ];
    for (final exe in candidates) {
      if (exe != 'ollama.exe' && !await File(exe).exists()) continue;
      try {
        await Process.start(exe, ['serve'], mode: ProcessStartMode.detached, runInShell: false);
        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (await probeOllama() != null) return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Checks [preferredBaseUrl] first, then falls back across `8080`, `11434` (Ollama), and `1234` (LM Studio).
  static Future<DetectedLocalServer?> detectBestLocalServer({String? preferredBaseUrl}) async {
    final pref = preferredBaseUrl?.trim().replaceAll(RegExp(r'/$'), '');
    if (pref != null && pref.isNotEmpty) {
      if (isOllamaUrl(pref)) {
        final ollama = await probeOllama(baseUrl: pref);
        if (ollama != null) return ollama;
      } else {
        final direct = await probeOpenAiCompatible(pref);
        if (direct != null) return direct;
      }
    }

    final llama = await probeOpenAiCompatible('http://127.0.0.1:8080', backendName: 'llama-server');
    if (llama != null) return llama;

    var ollama = await probeOllama();
    if (ollama != null) return ollama;

    final lmStudio = await probeOpenAiCompatible('http://127.0.0.1:1234', backendName: 'LM Studio');
    if (lmStudio != null) return lmStudio;

    if (await tryStartOllamaIfInstalled()) {
      ollama = await probeOllama();
      if (ollama != null) return ollama;
    }
    return null;
  }
}
