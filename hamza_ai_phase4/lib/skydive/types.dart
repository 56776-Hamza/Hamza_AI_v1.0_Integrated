import 'dart:convert';
import 'dart:typed_data';

/// Operating mode for the Skydive screen agent.
enum SkydiveMode {
  dryRun('Dry-run', 'Plans commands and previews targets without clicking or typing.'),
  guide('Guide', 'Draws boxes, arrows, step badges, and answer cards on screen. Never acts.'),
  drive('Drive', 'Executes real mouse and keyboard input on Windows. Esc twice stops everything.');

  const SkydiveMode(this.label, this.description);
  final String label;
  final String description;
}

/// Verdict returned by the Skydive safety gate.
enum SafetyVerdict { allow, confirm, deny }

/// Geometry of a captured display in global virtual-screen pixels.
class DisplayGeometry {
  const DisplayGeometry({
    required this.displayId,
    required this.x,
    required this.y,
    required this.widthPt,
    required this.heightPt,
    this.scale = 1.0,
    this.isMain = true,
  });

  final int displayId;
  final double x;
  final double y;
  final double widthPt;
  final double heightPt;
  final double scale;
  final bool isMain;

  Map<String, dynamic> toJson() => {
        'display_id': displayId,
        'x': x,
        'y': y,
        'width_pt': widthPt,
        'height_pt': heightPt,
        'scale': scale,
        'is_main': isMain,
      };
}

/// One captured, downscaled screen frame (encoded as PNG or JPEG).
class Frame {
  Frame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.t,
    this.mime = 'image/png',
    this.seq = 0,
    this.display,
    this.changed = true,
    this.diff = 0.0,
    this.label = '',
  });

  final Uint8List bytes;
  final String mime;
  final int width;
  final int height;
  final double t;
  final int seq;
  final DisplayGeometry? display;
  final bool changed;
  final double diff;
  final String label;

  String b64() => base64Encode(bytes);
  String dataUrl() => 'data:$mime;base64,${b64()}';
}

/// One turn message sent to an LLM provider.
class ChatTurnMessage {
  const ChatTurnMessage({required this.role, required this.content});
  final String role; // 'system' | 'user' | 'assistant'
  final String content;
}

/// Monotonic session clock + wall-clock anchor for six-clock telemetry.
class SessionClock {
  SessionClock()
      : _sw = Stopwatch()..start(),
        t0Wall = DateTime.now().millisecondsSinceEpoch / 1000.0;

  final Stopwatch _sw;
  final double t0Wall;

  double now() => _sw.elapsedMicroseconds / 1e6;
  double wall(double t) => t0Wall + t;
}

double? _msDelta(double? a, double? b) {
  if (a == null || b == null) return null;
  return double.parse(((b - a) * 1000.0).toStringAsFixed(1));
}

/// Six-clock latency record for a single command.
class ActionTiming {
  ActionTiming({
    required this.turn,
    required this.index,
    required this.command,
    this.frameT,
    this.requestT,
    this.headersT,
    this.lineStartT,
    this.lineDoneT,
    this.dispatchedT,
    this.appResponseT,
    this.feedbackT,
    Map<String, dynamic>? extra,
  }) : extra = extra ?? <String, dynamic>{};

  final int turn;
  final int index;
  final String command;
  double? frameT;
  double? requestT;
  double? headersT;
  double? lineStartT;
  double? lineDoneT;
  double? dispatchedT;
  double? appResponseT;
  double? feedbackT;
  final Map<String, dynamic> extra;

  Map<String, double?> clocks() {
    final headers = headersT ?? requestT;
    return {
      'observation': _msDelta(frameT, requestT),
      'transport': _msDelta(requestT, headersT),
      'inference': _msDelta(headers, lineStartT),
      'dispatch': _msDelta(lineDoneT, dispatchedT),
      'app_response': _msDelta(dispatchedT, appResponseT),
      'feedback': _msDelta(appResponseT, feedbackT),
      'line': _msDelta(lineStartT, lineDoneT),
      'total': _msDelta(frameT, dispatchedT),
    };
  }

  String format() {
    final c = clocks();
    String f(String name, String short) {
      final v = c[name];
      return '$short=${v == null ? '-' : v.toStringAsFixed(0)}';
    }

    return '${[
      f('observation', 'obs'),
      f('transport', 'net'),
      f('inference', 'inf'),
      f('line', 'line'),
      f('dispatch', 'disp'),
      f('app_response', 'app'),
      f('feedback', 'fb'),
      f('total', 'total'),
    ].join(' ')} ms';
  }

  Map<String, dynamic> toJson() => {
        'turn': turn,
        'index': index,
        'command': command,
        'clocks': clocks(),
        'extra': extra,
      };
}

/// Base result of parsing a line from the model stream.
sealed class ParsedLine {
  const ParsedLine();
}

/// A validated Skydive command parsed from one output line.
class SkydiveCommand extends ParsedLine {
  SkydiveCommand({
    required this.verb,
    required this.args,
    required this.raw,
    this.index = 0,
    this.source,
  });

  final String verb;
  final Map<String, dynamic> args;
  String raw;
  final int index;
  final String? source;

  String get asWritten => source ?? raw;
}

/// A rejected line from the model stream with its diagnostic reason.
class RejectedLine extends ParsedLine {
  const RejectedLine({
    required this.raw,
    required this.reason,
    this.index = 0,
  });

  final String raw;
  final String reason;
  final int index;
}

/// Result of running a command through the safety gate.
class SafetyDecision {
  const SafetyDecision({
    required this.verdict,
    required this.reason,
    this.risk = 0.0,
    this.source = 'local',
    this.rule = '',
  });

  final SafetyVerdict verdict;
  final String reason;
  final double risk;
  final String source;
  final String rule;
}

/// One visual overlay item drawn in Guide or Dry-Run preview mode.
class OverlayItem {
  OverlayItem({
    required this.verb,
    required this.args,
    required this.createdAt,
    this.id,
    this.keep = false,
  });

  final String verb;
  final Map<String, dynamic> args;
  final DateTime createdAt;
  final String? id;
  final bool keep;
}
