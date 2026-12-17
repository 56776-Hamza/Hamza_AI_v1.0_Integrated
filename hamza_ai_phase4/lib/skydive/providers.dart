import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'commands.dart';
import 'redact.dart';
import 'types.dart';

/// Supported Skydive / Hamza AI planner provider descriptors (`vendor:model`).
class ProviderTiming {
  final Stopwatch _sw = Stopwatch();
  double? headersMs;
  double? firstTokenMs;
  double? doneMs;
  int? inputTokens;
  int? outputTokens;

  void start() => _sw.start();
  void markHeaders() => headersMs ??= _sw.elapsedMicroseconds / 1000.0;
  void markToken() => firstTokenMs ??= _sw.elapsedMicroseconds / 1000.0;
  void markDone() => doneMs = _sw.elapsedMicroseconds / 1000.0;
}

abstract class SkydiveProvider {
  String get name;
  String get coordinateSpace;
  ProviderTiming get timing;

  Stream<String> stream(
    List<ChatTurnMessage> messages, {
    List<Frame> images = const [],
    int maxTokens = 800,
  });
}

/// Offline scripted Demo provider (`fake:demo`) so Skydive works immediately with zero keys or servers.
class FakeDemoProvider implements SkydiveProvider {
  FakeDemoProvider({required this.mode, this.model = 'demo'});

  final SkydiveMode mode;
  final String model;
  @override
  final ProviderTiming timing = ProviderTiming();

  @override
  String get name => 'fake:$model';

  @override
  String get coordinateSpace => spacePixels;

  @override
  Stream<String> stream(
    List<ChatTurnMessage> messages, {
    List<Frame> images = const [],
    int maxTokens = 800,
  }) async* {
    timing.start();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    timing.markHeaders();

    final frame = images.isNotEmpty ? images.last : null;
    final w = frame?.width ?? 1280;
    final h = frame?.height ?? 720;
    final cx = w ~/ 2;
    final cy = h ~/ 2;

    late final String script;
    if (mode == SkydiveMode.guide) {
      script = '''
answer "Here is a quick Guide preview on your screen:\\n1. Look at the highlighted target near the center ($cx, $cy).\\n2. Step 1 marks the primary focus area.\\n3. In Guide mode, Hamza AI Skydive only draws and explains — it never clicks."
box ${(cx - 120).clamp(0, w - 10)} ${(cy - 50).clamp(0, h - 10)} ${240.clamp(10, w)} ${100.clamp(10, h)} "Target area" color=cyan keep
step 1 $cx $cy "Start here" color=green keep
arrow ${(cx - 180).clamp(0, w - 1)} ${(cy - 110).clamp(0, h - 1)} ${(cx - 20).clamp(0, w - 1)} ${(cy - 20).clamp(0, h - 1)} "Focus" color=orange keep
done "Guide preview rendered on screen"
''';
    } else {
      script = '''
say "Demo run active: planning pointer and keyboard steps without touching external apps."
move $cx $cy
click $cx $cy
type "Hello from Hamza AI Skydive"
done "Demo completed safely"
''';
    }

    for (var i = 0; i < script.length; i += 14) {
      await Future<void>.delayed(const Duration(milliseconds: 18));
      timing.markToken();
      yield script.substring(i, (i + 14).clamp(0, script.length));
    }
    timing.markDone();
  }
}

/// Streams SSE JSON events from an HTTP POST endpoint.
Stream<Map<String, dynamic>> _streamSseJson({
  required String url,
  required Map<String, String> headers,
  required Map<String, dynamic> payload,
  required ProviderTiming timing,
  List<String> secrets = const [],
}) async* {
  final client = http.Client();
  try {
    final req = http.Request('POST', Uri.parse(url));
    req.headers.addAll(headers);
    req.body = jsonEncode(payload);
    final resp = await client.send(req).timeout(const Duration(minutes: 2));
    timing.markHeaders();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final errBody = await resp.stream.bytesToString();
      throw Exception('HTTP ${resp.statusCode} from ${Uri.parse(url).host}: ${redactProviderText(errBody, extra: secrets)}');
    }

    final lines = resp.stream.transform(utf8.decoder).transform(const LineSplitter());
    final dataLines = <String>[];
    await for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.isEmpty) {
        if (dataLines.isNotEmpty) {
          final joined = dataLines.join('\n').trim();
          dataLines.clear();
          if (joined == '[DONE]') return;
          if (joined.isNotEmpty) {
            final decoded = jsonDecode(joined);
            if (decoded is Map<String, dynamic>) yield decoded;
          }
        }
        continue;
      }
      if (line.startsWith('data:')) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }
    if (dataLines.isNotEmpty) {
      final joined = dataLines.join('\n').trim();
      if (joined != '[DONE]' && joined.isNotEmpty) {
        final decoded = jsonDecode(joined);
        if (decoded is Map<String, dynamic>) yield decoded;
      }
    }
  } finally {
    client.close();
  }
}

/// OpenAI-compatible Chat Completions SSE provider (llama-server, Ollama, LM Studio, OpenAI, OpenRouter).
class OpenAICompatibleSkydiveProvider implements SkydiveProvider {
  OpenAICompatibleSkydiveProvider({
    required this.vendor,
    required this.model,
    required this.baseUrl,
    this.apiKey,
    this.thinkOff = false,
  }) : coordinateSpace = modelCoordinateSpace(model);

  final String vendor;
  final String model;
  final String baseUrl;
  final String? apiKey;
  final bool thinkOff;

  @override
  final String coordinateSpace;
  @override
  final ProviderTiming timing = ProviderTiming();

  @override
  String get name => '$vendor:$model';

  @override
  Stream<String> stream(
    List<ChatTurnMessage> messages, {
    List<Frame> images = const [],
    int maxTokens = 800,
  }) async* {
    timing.start();
    final msgList = messages.map((m) => <String, dynamic>{'role': m.role, 'content': m.content}).toList();
    if (images.isNotEmpty) {
      if (msgList.isEmpty || msgList.last['role'] != 'user') {
        msgList.add(<String, dynamic>{'role': 'user', 'content': ''});
      }
      final text = msgList.last['content'] as String? ?? '';
      final parts = <Map<String, dynamic>>[
        for (final f in images)
          {'type': 'image_url', 'image_url': {'url': f.dataUrl()}},
        if (text.isNotEmpty) {'type': 'text', 'text': text},
      ];
      msgList.last['content'] = parts;
    }

    final cleanBase = baseUrl.replaceAll(RegExp(r'/$'), '');
    final endpoint = cleanBase.endsWith('/v1')
        ? '$cleanBase/chat/completions'
        : '$cleanBase/v1/chat/completions';

    final payload = <String, dynamic>{
      'model': model,
      'messages': msgList,
      'stream': true,
      'max_tokens': maxTokens,
      'temperature': 0.2,
      if (thinkOff) 'reasoning_effort': 'none',
      if (thinkOff) 'think': false,
    };

    final headers = <String, String>{'Content-Type': 'application/json'};
    if (apiKey != null && apiKey!.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiKey!.trim()}';
    }

    final secrets = apiKey != null ? [apiKey!.trim()] : const <String>[];
    await for (final ev in _streamSseJson(
      url: endpoint,
      headers: headers,
      payload: payload,
      timing: timing,
      secrets: secrets,
    )) {
      if (ev.containsKey('error')) {
        final err = ev['error'];
        final msg = err is Map ? '${err['message'] ?? err}' : '$err';
        throw Exception('$vendor error: ${redactProviderText(msg, extra: secrets)}');
      }
      final choices = ev['choices'] as List<dynamic>? ?? const [];
      for (final c in choices) {
        final delta = (c as Map)['delta'] as Map?;
        final text = delta?['content'] as String?;
        if (text != null && text.isNotEmpty) {
          timing.markToken();
          yield text;
        }
      }
      final usage = ev['usage'] as Map?;
      if (usage != null) {
        timing.inputTokens = usage['prompt_tokens'] as int?;
        timing.outputTokens = usage['completion_tokens'] as int?;
      }
    }
    timing.markDone();
  }
}

/// Google Gemini streaming SSE provider (`norm1000` coordinate grid).
class GeminiSkydiveProvider implements SkydiveProvider {
  GeminiSkydiveProvider({
    required String model,
    required this.apiKey,
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
  }) : model = model.startsWith('models/') ? model.substring(7) : model;

  final String model;
  final String apiKey;
  final String baseUrl;
  @override
  final ProviderTiming timing = ProviderTiming();

  @override
  String get name => 'gemini:$model';

  @override
  String get coordinateSpace => spaceNorm1000;

  @override
  Stream<String> stream(
    List<ChatTurnMessage> messages, {
    List<Frame> images = const [],
    int maxTokens = 800,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw Exception('Missing Gemini API key in Settings.');
    }
    timing.start();
    final system = messages.where((m) => m.role == 'system').map((m) => m.content).join('\n\n');
    final contents = <Map<String, dynamic>>[];
    for (final m in messages) {
      if (m.role == 'system') continue;
      contents.add({
        'role': m.role == 'assistant' ? 'model' : 'user',
        'parts': <Map<String, dynamic>>[
          {'text': m.content},
        ],
      });
    }
    if (images.isNotEmpty) {
      if (contents.isEmpty || contents.last['role'] != 'user') {
        contents.add({'role': 'user', 'parts': <Map<String, dynamic>>[]});
      }
      final parts = contents.last['parts'] as List<Map<String, dynamic>>;
      final imgParts = [
        for (final f in images)
          {
            'inline_data': {'mime_type': f.mime, 'data': f.b64()}
          }
      ];
      contents.last['parts'] = [...imgParts, ...parts];
    }

    final payload = <String, dynamic>{
      'contents': contents,
      'generationConfig': {'maxOutputTokens': maxTokens, 'temperature': 0.2},
      if (system.isNotEmpty) 'systemInstruction': {'parts': [{'text': system}]},
    };

    final cleanBase = baseUrl.replaceAll(RegExp(r'/$'), '');
    final url = '$cleanBase/models/$model:streamGenerateContent?alt=sse';
    final headers = {'x-goog-api-key': apiKey.trim(), 'Content-Type': 'application/json'};

    await for (final ev in _streamSseJson(
      url: url,
      headers: headers,
      payload: payload,
      timing: timing,
      secrets: [apiKey.trim()],
    )) {
      if (ev.containsKey('error')) {
        final err = ev['error'] as Map?;
        throw Exception('Gemini error: ${redactProviderText('${err?['message'] ?? ev['error']}', extra: [apiKey])}');
      }
      for (final cand in (ev['candidates'] as List<dynamic>? ?? const [])) {
        final parts = ((cand as Map)['content'] as Map?)?['parts'] as List<dynamic>? ?? const [];
        for (final p in parts) {
          final part = p as Map;
          if (part['thought'] == true) continue;
          final text = part['text'] as String?;
          if (text != null && text.isNotEmpty) {
            timing.markToken();
            yield text;
          }
        }
      }
    }
    timing.markDone();
  }
}

/// Anthropic Messages streaming SSE provider.
class AnthropicSkydiveProvider implements SkydiveProvider {
  AnthropicSkydiveProvider({
    required this.model,
    required this.apiKey,
    this.baseUrl = 'https://api.anthropic.com/v1',
  });

  final String model;
  final String apiKey;
  final String baseUrl;
  @override
  final ProviderTiming timing = ProviderTiming();

  @override
  String get name => 'anthropic:$model';

  @override
  String get coordinateSpace => spacePixels;

  @override
  Stream<String> stream(
    List<ChatTurnMessage> messages, {
    List<Frame> images = const [],
    int maxTokens = 800,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw Exception('Missing Anthropic API key in Settings.');
    }
    timing.start();
    final system = messages.where((m) => m.role == 'system').map((m) => m.content).join('\n\n');
    final convo = <Map<String, dynamic>>[];
    for (final m in messages) {
      if (m.role == 'system') continue;
      convo.add({
        'role': m.role,
        'content': <Map<String, dynamic>>[
          {'type': 'text', 'text': m.content},
        ],
      });
    }
    if (images.isNotEmpty) {
      if (convo.isEmpty || convo.last['role'] != 'user') {
        convo.add({'role': 'user', 'content': <Map<String, dynamic>>[]});
      }
      final blocks = [
        for (final f in images)
          {
            'type': 'image',
            'source': {'type': 'base64', 'media_type': f.mime, 'data': f.b64()},
          }
      ];
      convo.last['content'] = [...blocks, ...(convo.last['content'] as List)];
    }

    final payload = <String, dynamic>{
      'model': model,
      'max_tokens': maxTokens,
      'messages': convo,
      'stream': true,
      if (system.isNotEmpty) 'system': system,
    };

    final cleanBase = baseUrl.replaceAll(RegExp(r'/$'), '');
    final headers = {
      'x-api-key': apiKey.trim(),
      'anthropic-version': '2023-06-01',
      'Content-Type': 'application/json',
    };

    await for (final ev in _streamSseJson(
      url: '$cleanBase/messages',
      headers: headers,
      payload: payload,
      timing: timing,
      secrets: [apiKey.trim()],
    )) {
      final kind = ev['type'];
      if (kind == 'content_block_delta') {
        final delta = ev['delta'] as Map?;
        if (delta?['type'] == 'text_delta') {
          final text = delta?['text'] as String?;
          if (text != null && text.isNotEmpty) {
            timing.markToken();
            yield text;
          }
        }
      } else if (kind == 'error') {
        throw Exception('Anthropic error: ${ev['error']}');
      } else if (kind == 'message_stop') {
        timing.markDone();
        return;
      }
    }
    timing.markDone();
  }
}

/// Resolves a `vendor:model` spec into a concrete [SkydiveProvider].
SkydiveProvider createSkydiveProvider({
  required String spec,
  required SkydiveMode mode,
  required String localBaseUrl,
  String? apiKey,
}) {
  final idx = spec.indexOf(':');
  final vendor = (idx >= 0 ? spec.substring(0, idx) : 'local').trim().toLowerCase();
  final model = (idx >= 0 ? spec.substring(idx + 1) : spec).trim();

  switch (vendor) {
    case 'fake':
      return FakeDemoProvider(mode: mode, model: model.isEmpty ? 'demo' : model);
    case 'gemini':
      return GeminiSkydiveProvider(
        model: model.isEmpty ? 'gemini-2.5-flash' : model,
        apiKey: apiKey ?? '',
      );
    case 'anthropic':
      return AnthropicSkydiveProvider(
        model: model.isEmpty ? 'claude-sonnet-4-20250514' : model,
        apiKey: apiKey ?? '',
      );
    case 'openai':
      return OpenAICompatibleSkydiveProvider(
        vendor: 'openai',
        model: model.isEmpty ? 'gpt-4o-mini' : model,
        baseUrl: 'https://api.openai.com/v1',
        apiKey: apiKey,
      );
    case 'openrouter':
      return OpenAICompatibleSkydiveProvider(
        vendor: 'openrouter',
        model: model.isEmpty ? 'anthropic/claude-3.5-sonnet' : model,
        baseUrl: 'https://openrouter.ai/api/v1',
        apiKey: apiKey,
      );
    case 'ollama':
      return OpenAICompatibleSkydiveProvider(
        vendor: 'ollama',
        model: model.isEmpty ? 'qwen2.5vl:7b' : model,
        baseUrl: 'http://127.0.0.1:11434/v1',
        apiKey: apiKey,
        thinkOff: true,
      );
    default:
      return OpenAICompatibleSkydiveProvider(
        vendor: vendor.isEmpty ? 'local' : vendor,
        model: model.isEmpty ? 'local-model' : model,
        baseUrl: localBaseUrl,
        apiKey: apiKey,
      );
  }
}
