import 'types.dart';

/// Draw-line grammar, validation, 0-1000 grid scaling, and overlay budget.
const List<String> drawShapes = [
  'box', 'highlight', 'circle', 'ellipse', 'line', 'arrow', 'stroke',
  'step', 'label', 'card', 'text', 'pen', 'marker', 'erase', 'answer',
];

final Set<String> drawVerbs = {...drawShapes, 'clear'};

const Map<String, String> drawAliases = {
  'rect': 'box',
  'rectangle': 'box',
  'oval': 'ellipse',
  'polyline': 'stroke',
  'highlighter': 'marker',
  'badge': 'step',
  'eraser': 'erase',
  'callout': 'card',
};

const Set<String> elementDrawShapes = {
  'box', 'highlight', 'circle', 'ellipse', 'arrow', 'step', 'label', 'card', 'answer',
};
final Set<String> elementDrawVerbs = elementDrawShapes.map((s) => 'el_$s').toSet();
final Set<String> allDrawVerbs = {...drawVerbs, ...elementDrawVerbs};

const int maxDrawLabel = 120;
const int maxDrawText = 120;
const int maxDrawCard = 600;
const int maxDrawAnswer = 4000;
const int maxDrawStrokePoints = 48;
const int maxDrawInkMoves = 64;
const int maxDrawStep = 99;
const int maxDrawWidth = 24;
const Map<String, int> speedPresets = {'slow': 300, 'normal': 700, 'fast': 1600};
const int minDrawSpeed = 50;
const int maxDrawSpeed = 4000;
const int minDrawAlpha = 0x40;

const Set<String> drawColors = {
  'red', 'orange', 'yellow', 'green', 'mint', 'teal', 'cyan', 'blue',
  'indigo', 'purple', 'pink', 'brown', 'gray', 'white', 'black',
};

const Set<String> _labeledVerbs = {'box', 'highlight', 'circle', 'ellipse', 'arrow', 'step'};
const Set<String> _needsTextVerbs = {'label', 'card', 'text', 'answer'};
const Set<String> _widthVerbs = {'line', 'arrow', 'stroke', 'pen', 'marker', 'box', 'highlight', 'circle', 'ellipse'};
const Set<String> _iconVerbs = {'label', 'card', 'step', 'answer'};
const Set<String> _pacedVerbs = {'stroke', 'pen', 'marker'};

const Map<String, int> _numCounts = {
  'box': 4, 'highlight': 4, 'ellipse': 4, 'circle': 3, 'line': 4,
  'arrow': 4, 'label': 2, 'card': 2, 'text': 2,
};

const Map<String, String> _needsMsg = {
  'box': 'box needs X Y W H or #N',
  'highlight': 'highlight needs X Y W H',
  'ellipse': 'ellipse needs X Y W H or #N',
  'circle': 'circle needs X Y R',
  'line': 'line needs X1 Y1 X2 Y2',
  'arrow': 'arrow needs X1 Y1 X2 Y2',
  'label': 'label needs X Y "text" or #N "text"',
  'card': 'card needs X Y "text" or #N "text"',
  'text': 'text needs X Y "text"',
  'stroke': 'stroke needs 2-48 points: X1 Y1 X2 Y2 ...',
  'pen': 'pen needs X Y then moves DX DY',
  'marker': 'marker needs X Y then moves DX DY',
  'step': 'step needs K X Y or K #N',
  'erase': 'erase needs @id or X Y W H',
  'answer': 'answer needs "text" (answer "...", answer #N "...", answer X Y "...")',
};

final RegExp _idRe = RegExp(r'^[A-Za-z0-9_-]{1,24}$');
final RegExp _hexRe = RegExp(r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final RegExp _iconRe = RegExp(r'^[a-z0-9.]{1,48}$');
final RegExp _numRe = RegExp(r'^-?\d+(?:\.\d+)?$');
final RegExp _elemRe = RegExp(r'^#(\d{1,6})$');
final RegExp _tokenRe = RegExp(r'"(?:[^"\\]|\\.)*"|\x27(?:[^\x27\\]|\\.)*\x27|[^\s,"\x27]+');
final RegExp _sepRe = RegExp(r'[\s,]*');
final RegExp _asksSecretRe = RegExp(
  r'\b(?:enter|type|give|send|share|tell|provide|paste|input|write|re-?enter|confirm|submit|say|read out|what(?:\x27s| is))\b'
  r'[^.\n]{0,30}?\b(?:password|passcode|passphrase|pin|(?:verification|security|one[- ]time|2fa|login|sms|authentication) code)s?\b',
  caseSensitive: false,
);
final RegExp _mdLinkRe = RegExp(r'\[([^\]\n]*)\]\(([^)\n]*)\)');
final RegExp _autolinkRe = RegExp(r'<([a-zA-Z][a-zA-Z0-9+.-]*:[^>\s]*)>');

bool asksForSecret(String text) => _asksSecretRe.hasMatch(text);

String stripDrawLinks(String text) =>
    text.replaceAllMapped(_mdLinkRe, (m) => m.group(1)!).replaceAllMapped(_autolinkRe, (m) => m.group(1)!);

String quoteCmdText(String text) {
  final escaped = text
      .replaceAll('\\', '\\\\')
      .replaceAll('"', '\\"')
      .replaceAll('\n', '\\n')
      .replaceAll('\t', '\\t');
  return '"$escaped"';
}

String unquoteCmdText(String text) {
  var s = text.trim();
  if (s.length >= 2 && s[0] == s[s.length - 1] && (s[0] == '"' || s[0] == "'")) {
    s = s.substring(1, s.length - 1);
    final out = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final ch = s[i];
      if (ch == '\\' && i + 1 < s.length) {
        final nxt = s[i + 1];
        switch (nxt) {
          case 'n':
            out.write('\n');
          case 't':
            out.write('\t');
          case '"':
            out.write('"');
          case "'":
            out.write("'");
          case '\\':
            out.write('\\');
          default:
            out.write('\\$nxt');
        }
        i += 2;
        continue;
      }
      out.write(ch);
      i++;
    }
    return out.toString();
  }
  return s;
}

String baseDrawVerb(String verb) => elementDrawVerbs.contains(verb) ? verb.substring(3) : verb;

bool _isPrintable(String text, {bool allowNewlines = false}) {
  for (final r in text.runes) {
    if (allowNewlines && (r == 10 || r == 9)) continue;
    if (r < 32 || r == 127) return false;
  }
  return true;
}

List<String>? _tokenizeDraw(String rest) {
  final out = <String>[];
  var i = 0;
  while (true) {
    final sepMatch = _sepRe.matchAsPrefix(rest, i);
    i = sepMatch?.end ?? i;
    if (i >= rest.length) return out;
    final tokMatch = _tokenRe.matchAsPrefix(rest, i);
    if (tokMatch == null) return null;
    out.add(tokMatch.group(0)!);
    i = tokMatch.end;
  }
}

int? _parseIntToken(String t) {
  if (!_numRe.hasMatch(t)) return null;
  final v = double.tryParse(t);
  if (v == null || v < -2147483648 || v > 2147483647) return null;
  return v.round();
}

bool _isQuotedToken(String t) =>
    t.length >= 2 && (t[0] == '"' || t[0] == "'") && t[t.length - 1] == t[0];

(String?, String?) _parseDrawText(String raw, String verb) {
  var text = unquoteCmdText(raw);
  if (verb == 'card' || verb == 'answer') {
    final limit = verb == 'card' ? maxDrawCard : maxDrawAnswer;
    text = text.trim();
    if (text.isEmpty) return (null, '$verb needs text');
    if (text.length > limit) return (null, '$verb text longer than $limit chars');
    if (!_isPrintable(text, allowNewlines: true)) {
      return (null, '$verb text has control characters');
    }
    text = stripDrawLinks(text);
  } else {
    text = text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
    final limit = verb == 'text' ? maxDrawText : maxDrawLabel;
    if (_needsTextVerbs.contains(verb) && text.isEmpty) {
      return (null, '$verb needs text');
    }
    if (text.length > limit || !_isPrintable(text)) {
      return (null, '$verb text must be 1-$limit printable chars on one line');
    }
  }
  if (asksForSecret(text)) {
    return (null, '$verb text asks for a password or code: Skydive never asks for one on screen');
  }
  return (text, null);
}

(Map<String, dynamic>?, String?) _parseDrawOptions(String verb, List<String> opts) {
  final out = <String, dynamic>{};
  for (final o in opts) {
    final eqIdx = o.indexOf('=');
    final hasEq = eqIdx >= 0;
    final key = (hasEq ? o.substring(0, eqIdx) : o).toLowerCase();
    final value = hasEq ? o.substring(eqIdx + 1) : '';
    if (o.startsWith('@') || (key == 'id' && hasEq)) {
      final name = o.startsWith('@') ? o.substring(1) : value;
      if (!_idRe.hasMatch(name)) {
        return (null, 'bad id $o: 1-24 letters, digits, - or _');
      }
      out['id'] = name;
    } else if (key == 'keep' && !hasEq) {
      out['keep'] = true;
    } else if (key == 'straight' && !hasEq && verb == 'arrow') {
      out['straight'] = true;
    } else if (((key == 'color' || key == 'colour') && hasEq) || (!hasEq && drawColors.contains(key))) {
      final c = hasEq ? value : key;
      final lc = c.toLowerCase();
      if (drawColors.contains(lc)) {
        out['color'] = lc;
      } else if (_hexRe.hasMatch(c)) {
        if (c.length == 9 && int.parse(c.substring(7), radix: 16) < minDrawAlpha) {
          return (null, 'color $c is nearly invisible');
        }
        out['color'] = lc;
      } else {
        return (null, 'unknown color $c');
      }
    } else if (key == 'icon' && hasEq && _iconVerbs.contains(verb)) {
      if (!_iconRe.hasMatch(value)) return (null, 'bad icon $value');
      if (value == 'apple.logo' || value == 'applelogo') {
        return (null, 'icon $value is not allowed');
      }
      out['icon'] = value;
    } else if (key == 'width' && hasEq && _widthVerbs.contains(verb)) {
      final w = _parseIntToken(value);
      if (w == null || w < 1 || w > maxDrawWidth) {
        return (null, 'width must be 1-$maxDrawWidth');
      }
      out['width'] = w;
    } else if (key == 'speed' && hasEq && _pacedVerbs.contains(verb)) {
      final s = speedPresets[value.toLowerCase()] ?? _parseIntToken(value);
      if (s == null || s < minDrawSpeed || s > maxDrawSpeed) {
        return (null, 'speed must be slow, normal, fast or $minDrawSpeed-$maxDrawSpeed');
      }
      out['speed'] = s;
    } else {
      return (null, 'unknown $verb option $o');
    }
  }
  return (out, null);
}

/// Formats a draw command into its canonical line representation.
String formatDrawLine(SkydiveCommand cmd) {
  final a = cmd.args;
  final verb = baseDrawVerb(cmd.verb);
  final parts = <String>[verb];
  if (verb == 'step') parts.add('${a['n']}');
  if (a.containsKey('el')) {
    parts.add('#${a['el']}');
  } else if ((verb == 'box' || verb == 'highlight' || verb == 'ellipse' || verb == 'erase') &&
      a.containsKey('w')) {
    parts.addAll(['${a['x']}', '${a['y']}', '${a['w']}', '${a['h']}']);
  } else if (verb == 'circle') {
    parts.addAll(['${a['x']}', '${a['y']}', '${a['r']}']);
  } else if (verb == 'line' || verb == 'arrow') {
    parts.addAll(['${a['x1']}', '${a['y1']}', '${a['x2']}', '${a['y2']}']);
  } else if (verb == 'stroke') {
    for (final pt in (a['pts'] as List<List<int>>)) {
      parts.addAll(['${pt[0]}', '${pt[1]}']);
    }
  } else if (verb == 'pen' || verb == 'marker') {
    parts.addAll(['${a['x']}', '${a['y']}']);
    for (final m in (a['moves'] as List<List<int>>)) {
      parts.addAll(['${m[0]}', '${m[1]}']);
    }
  } else if (a.containsKey('x')) {
    parts.addAll(['${a['x']}', '${a['y']}']);
  }
  if (a['label'] is String && (a['label'] as String).isNotEmpty) {
    parts.add(quoteCmdText(a['label'] as String));
  }
  if (a['text'] is String && (a['text'] as String).isNotEmpty) {
    parts.add(quoteCmdText(a['text'] as String));
  }
  if (a.containsKey('id')) parts.add('@${a['id']}');
  if (a.containsKey('color')) parts.add('color=${a['color']}');
  if (a.containsKey('icon')) parts.add('icon=${a['icon']}');
  if (a.containsKey('width')) parts.add('width=${a['width']}');
  if (a.containsKey('speed')) parts.add('speed=${a['speed']}');
  if (a['straight'] == true) parts.add('straight');
  if (a['keep'] == true) parts.add('keep');
  return parts.join(' ');
}

/// Parses one draw line, returning a [SkydiveCommand], [RejectedLine], or `null` for prose.
ParsedLine? parseDrawLine({
  required String verb,
  required String verbWord,
  required String rest,
  required String raw,
  required int index,
  required bool Function(int x, int y) inBounds,
  required int? width,
  required int? height,
  Map<int, Map<String, dynamic>>? elements,
}) {
  final proseOk = verbWord.isNotEmpty && verbWord[0].toUpperCase() == verbWord[0] &&
      verbWord[0].toLowerCase() != verbWord[0];

  ParsedLine? bad(String reason) =>
      proseOk ? null : RejectedLine(raw: raw, reason: reason, index: index);

  if (verb == 'clear') {
    return rest.isEmpty
        ? SkydiveCommand(
            verb: 'clear',
            args: {},
            raw: 'clear',
            index: index,
            source: raw != 'clear' ? raw : null,
          )
        : null;
  }

  final toks = _tokenizeDraw(rest);
  if (toks == null) return bad('unterminated quoted string');
  if (verb == 'answer' && toks.isNotEmpty && toks[0].startsWith(':')) {
    toks[0] = toks[0].substring(1);
    if (toks[0].isEmpty) toks.removeAt(0);
  }

  var first = toks.isNotEmpty ? toks[0] : '';
  var starts = first.isNotEmpty &&
      (_parseIntToken(first) != null ||
          _elemRe.hasMatch(first) ||
          _isQuotedToken(first) ||
          (verb == 'erase' && first.startsWith('@')));

  if (verb == 'answer' && toks.isNotEmpty && !starts && !proseOk) {
    final body = rest.replaceFirst(RegExp(r'^:+'), '').trim().replaceAll('"', '\\"');
    toks
      ..clear()
      ..add('"$body"');
    first = toks[0];
    starts = true;
  }
  if (!starts) return null;

  final args = <String, dynamic>{};
  var i = 0;
  int? elementId;
  final nums = <int>[];

  if (verb == 'step') {
    final k = _parseIntToken(first);
    if (k == null) return bad(_needsMsg['step']!);
    if (k < 1 || k > maxDrawStep) return bad('step number must be 1-$maxDrawStep');
    args['n'] = k;
    i = 1;
  }

  final elemMatch = i < toks.length ? _elemRe.firstMatch(toks[i]) : null;
  if (elemMatch != null) {
    if (!elementDrawShapes.contains(verb)) {
      return bad('$verb takes coordinates, not #N');
    }
    elementId = int.parse(elemMatch.group(1)!);
    i++;
  } else {
    while (i < toks.length) {
      final v = _parseIntToken(toks[i]);
      if (v == null) break;
      nums.add(v);
      i++;
    }
  }

  String? text;
  if (i < toks.length && _isQuotedToken(toks[i])) {
    final (parsedText, textErr) = _parseDrawText(toks[i], verb);
    if (textErr != null) return bad(textErr);
    if (!_labeledVerbs.contains(verb) && !_needsTextVerbs.contains(verb)) {
      return bad('$verb takes no text');
    }
    text = parsedText;
    i++;
  }

  final (opts, optErr) = _parseDrawOptions(verb, toks.sublist(i));
  if (optErr != null) return bad(optErr);
  if (_needsTextVerbs.contains(verb) && text == null) {
    return bad(_needsMsg[verb]!);
  }

  late final String kind;
  if (elementId != null) {
    if (elements == null) return bad('no element table this turn; use coordinates');
    final el = elements[elementId];
    if (el == null) return bad('no element #$elementId in the table');
    args['el'] = elementId;
    args['element'] = el;
    kind = 'el_$verb';
  } else {
    kind = verb;
    final n = nums.length;
    if (_numCounts.containsKey(verb)) {
      if (n != _numCounts[verb]) return bad(_needsMsg[verb]!);
    } else if (verb == 'step') {
      if (n != 2) return bad(_needsMsg['step']!);
    } else if (verb == 'stroke') {
      if (n.isOdd || n < 4 || n > 2 * maxDrawStrokePoints) return bad(_needsMsg['stroke']!);
    } else if (verb == 'pen' || verb == 'marker') {
      if (n.isOdd || n < 4 || n > 2 + 2 * maxDrawInkMoves) {
        return bad('$verb needs X Y then 1-$maxDrawInkMoves moves DX DY');
      }
    } else if (verb == 'erase') {
      if (n == 0 && opts!.containsKey('id') && opts.length == 1) {
        // valid
      } else if (n != 4 || opts!.isNotEmpty) {
        return bad(_needsMsg['erase']!);
      }
    } else if (verb == 'answer') {
      if (n != 0 && n != 2) return bad(_needsMsg['answer']!);
    }

    if (verb == 'box' || verb == 'highlight' || verb == 'ellipse' || (verb == 'erase' && n == 4)) {
      final x = nums[0], y = nums[1], bw = nums[2], bh = nums[3];
      if (!inBounds(x, y)) return bad('$verb corner $x,$y outside screenshot');
      if (bw <= 0 || bh <= 0) return bad('$verb needs positive W H');
      if (width != null && height != null && (x + bw > width || y + bh > height)) {
        return bad('$verb $x,$y ${bw}x$bh runs outside screenshot');
      }
      args.addAll({'x': x, 'y': y, 'w': bw, 'h': bh});
    } else if (verb == 'circle') {
      final x = nums[0], y = nums[1], r = nums[2];
      if (!inBounds(x, y)) return bad('circle centre $x,$y outside screenshot');
      if (r <= 0) return bad('circle needs a positive R');
      if (width != null && height != null && r > (width > height ? width : height)) {
        return bad('circle R larger than the screenshot');
      }
      args.addAll({'x': x, 'y': y, 'r': r});
    } else if (verb == 'line' || verb == 'arrow') {
      final x1 = nums[0], y1 = nums[1], x2 = nums[2], y2 = nums[3];
      if (!inBounds(x1, y1) || !inBounds(x2, y2)) return bad('$verb point outside screenshot');
      if (x1 == x2 && y1 == y2) return bad('$verb needs two different points');
      args.addAll({'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2});
    } else if (verb == 'stroke') {
      final pts = <List<int>>[];
      for (var j = 0; j < n; j += 2) {
        if (!inBounds(nums[j], nums[j + 1])) return bad('stroke point outside screenshot');
        pts.add([nums[j], nums[j + 1]]);
      }
      args['pts'] = pts;
    } else if (verb == 'pen' || verb == 'marker') {
      var cx = nums[0], cy = nums[1];
      if (!inBounds(cx, cy)) return bad('$verb start $cx,$cy outside screenshot');
      final moves = <List<int>>[];
      for (var j = 2; j < n; j += 2) {
        cx += nums[j];
        cy += nums[j + 1];
        if (!inBounds(cx, cy)) return bad('$verb runs outside screenshot at $cx,$cy');
        moves.add([nums[j], nums[j + 1]]);
      }
      args.addAll({'x': nums[0], 'y': nums[1], 'moves': moves});
    } else if (n == 2) {
      final x = nums[0], y = nums[1];
      if (!inBounds(x, y)) return bad('$verb $x,$y outside screenshot');
      args.addAll({'x': x, 'y': y});
    }
  }

  if (text != null) {
    args[_needsTextVerbs.contains(verb) ? 'text' : 'label'] = text;
  }
  args.addAll(opts!);
  final cmd = SkydiveCommand(verb: kind, args: args, raw: raw, index: index);
  final formatted = formatDrawLine(cmd);
  if (formatted != raw) {
    return SkydiveCommand(verb: kind, args: args, raw: formatted, index: index, source: raw);
  }
  return cmd;
}

/// Converts a draw command from 0-1000 normalized coordinates to frame pixels.
ParsedLine drawToFrame(
  SkydiveCommand cmd,
  int width,
  int height,
  int Function(int val, int size) gridToPx,
  int Function(int val, int size) gridLenToPx,
) {
  if (!drawVerbs.contains(cmd.verb)) return cmd;
  final a = Map<String, dynamic>.from(cmd.args);
  for (final pair in const [('x', 'y'), ('x1', 'y1'), ('x2', 'y2')]) {
    if (a.containsKey(pair.$1)) {
      a[pair.$1] = gridToPx(a[pair.$1] as int, width);
      a[pair.$2] = gridToPx(a[pair.$2] as int, height);
    }
  }
  if ((cmd.verb == 'line' || cmd.verb == 'arrow') &&
      a['x1'] == a['x2'] &&
      a['y1'] == a['y2']) {
    return RejectedLine(
      raw: cmd.asWritten,
      reason: '${cmd.verb} needs two different points in pixels',
      index: cmd.index,
    );
  }
  if (a.containsKey('w')) {
    final x = a['x'] as int;
    final y = a['y'] as int;
    final gw = gridLenToPx(a['w'] as int, width);
    final gh = gridLenToPx(a['h'] as int, height);
    a['w'] = gw < (width - x) ? gw : (width - x);
    a['h'] = gh < (height - y) ? gh : (height - y);
  }
  if (a.containsKey('r')) {
    a['r'] = gridLenToPx(a['r'] as int, ((width + height) / 2).round());
  }
  if (a.containsKey('pts')) {
    a['pts'] = (a['pts'] as List<List<int>>)
        .map((p) => [gridToPx(p[0], width), gridToPx(p[1], height)])
        .toList();
  }
  if (a.containsKey('moves')) {
    var gx = cmd.args['x'] as int;
    var gy = cmd.args['y'] as int;
    var x = a['x'] as int;
    var y = a['y'] as int;
    final moves = <List<int>>[];
    for (final m in (a['moves'] as List<List<int>>)) {
      gx += m[0];
      gy += m[1];
      final nx = gridToPx(gx, width);
      final ny = gridToPx(gy, height);
      moves.add([nx - x, ny - y]);
      x = nx;
      y = ny;
    }
    if (!moves.any((m) => m[0] != 0 || m[1] != 0)) {
      return RejectedLine(
        raw: cmd.asWritten,
        reason: '${cmd.verb} needs a path longer than one pixel',
        index: cmd.index,
      );
    }
    a['moves'] = moves;
  }
  final out = SkydiveCommand(
    verb: cmd.verb,
    args: a,
    raw: cmd.raw,
    index: cmd.index,
    source: cmd.asWritten,
  );
  out.raw = formatDrawLine(out);
  return out;
}

/// Rate and count limits for overlay drawings.
class DrawBudget {
  DrawBudget({
    this.perTurn = 12,
    this.perWindow = 24,
    this.windowS = 10.0,
    this.maxKept = 8,
    this.answersPerTurn = 2,
  });

  final int perTurn;
  final int perWindow;
  final double windowS;
  final int maxKept;
  final int answersPerTurn;

  final List<double> _times = [];
  int _turnCount = 0;
  int _turnAnswers = 0;
  final Set<String> _kept = {};
  int _keptAnonymous = 0;

  void newTurn() {
    _turnCount = 0;
    _turnAnswers = 0;
  }

  String? check(SkydiveCommand cmd, double now) {
    final verb = baseDrawVerb(cmd.verb);
    if (verb == 'clear') {
      _kept.clear();
      _keptAnonymous = 0;
      return null;
    }
    if (verb == 'erase') {
      if (cmd.args['id'] is String) _kept.remove(cmd.args['id']);
      return null;
    }
    _times.removeWhere((t) => now - t >= windowS);
    if (_turnCount >= perTurn) {
      return 'too many drawings this turn (at most $perTurn); clear or erase first';
    }
    if (_times.length >= perWindow) {
      return 'drawing too fast (at most $perWindow in ${windowS.toStringAsFixed(0)} s)';
    }
    if (verb == 'answer' && _turnAnswers >= answersPerTurn) {
      return 'at most $answersPerTurn answer cards per turn';
    }
    if (cmd.args['keep'] == true) {
      final name = cmd.args['id'] as String?;
      if ((name == null || !_kept.contains(name)) &&
          _kept.length + _keptAnonymous >= maxKept) {
        return 'at most $maxKept kept drawings; erase or clear first';
      }
      if (name != null) {
        _kept.add(name);
      } else {
        _keptAnonymous++;
      }
    } else if (cmd.args['id'] is String) {
      _kept.remove(cmd.args['id']);
    }
    _turnCount++;
    if (verb == 'answer') _turnAnswers++;
    _times.add(now);
    return null;
  }

  void cleared() {
    _kept.clear();
    _keptAnonymous = 0;
  }
}
