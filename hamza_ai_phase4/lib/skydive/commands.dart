import 'draw.dart';
import 'keys.dart';
import 'open_links.dart';
import 'types.dart';

/// Incremental line-command grammar, parser, 0-1000 grid conversion, and stream guard.
const String spacePixels = 'pixels';
const String spaceNorm1000 = 'norm1000';
const int gridSize = 1000;

const int maxWaitMs = 10000;
const int minCopyPx = 8;
const int maxTypeChars = 2000;
const int maxPointChars = 200;
const int maxOpenChars = 200;
const int maxLabelChars = 120;
const int maxElementId = 100000;
const int maxStrokesPerTurn = 6;
const int maxStrokePoints = 40;

final Set<String> allVerbs = {
  'move', 'click', 'double', 'drag', 'scroll', 'type', 'press', 'hold',
  'release', 'wait', 'inspect', 'say', 'done', 'task', 'note', 'point',
  'focus', 'open', 'ink', 'copy', ...drawVerbs,
};

const Map<String, String> verbAliases = {
  'doubleclick': 'double',
  'double_click': 'double',
  'dblclick': 'double',
  'rightclick': 'click',
  'right_click': 'click',
  'mouse_move': 'move',
  'hover': 'move',
  'key': 'press',
  'hotkey': 'press',
  'keypress': 'press',
  'sleep': 'wait',
  'finish': 'done',
  'write': 'type',
  ...drawAliases,
};

const Set<String> elementVerbs = {'el_press', 'el_type', 'el_focus'};
final Set<String> mutatingVerbs = {
  'click', 'double', 'drag', 'type', 'press', 'hold', 'scroll', 'open', 'copy',
  ...elementVerbs,
};
const Set<String> pointerVerbs = {'move', 'click', 'double', 'drag', 'scroll', 'inspect'};
const Set<String> rectVerbs = {'inspect', 'highlight', 'copy'};
final Set<String> showVerbs = {'point_at', 'el_point', ...allDrawVerbs};
final Set<String> coordVerbs = {...pointerVerbs, 'point_at', 'circle', 'arrow', 'highlight', 'copy'};
final Set<String> guideVerbs = {'say', 'done', 'note', 'task', 'wait', 'inspect', ...showVerbs};
const Set<String> stringVerbs = {'type', 'say', 'done', 'note', 'point', 'open'};

final RegExp _prefixRe = RegExp(r'^\s*(?:[-*•>]+\s*|\d+[.)]\s+|`+)?');
final RegExp _funcCallRe = RegExp(r'^([A-Za-z_]+)\((.*)\)\s*;?$');
final RegExp _verbHeadRe = RegExp(r'^([A-Za-z_]+)\b(.*)$', dotAll: true);
final RegExp _numRe = RegExp(r'^-?\d+(?:\.\d+)?$');
final RegExp _pointAtRe = RegExp(r'^(-?\d+(?:\.\d+)?)[\s,]+(-?\d+(?:\.\d+)?)(.*)$', dotAll: true);
final RegExp _elementRe = RegExp(r'^#(\d{1,6})\b(.*)$', dotAll: true);

String _translateSmartQuotes(String line) => line
    .replaceAll('\u201C', '"')
    .replaceAll('\u201D', '"')
    .replaceAll('\u201E', '"')
    .replaceAll('\u2018', "'")
    .replaceAll('\u2019', "'");

String _cleanLine(String line) {
  var s = _translateSmartQuotes(line).trim();
  s = s.replaceFirst(_prefixRe, '');
  s = s.replaceFirst(RegExp(r'`+$'), '').trim();
  s = s.replaceFirstMapped(_funcCallRe, (m) => '${m.group(1)} ${m.group(2)}');
  return s;
}

bool _unterminatedQuote(String text) {
  final s = text.trim();
  if (s.isEmpty || (s[0] != '"' && s[0] != "'")) return false;
  var i = 1;
  while (i < s.length) {
    if (s[i] == '\\') {
      i += 2;
      continue;
    }
    if (s[i] == s[0]) return false;
    i++;
  }
  return true;
}

List<int>? _parseNums(List<String> tokens, int count) {
  if (tokens.length < count) return null;
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final t = tokens[i];
    if (!_numRe.hasMatch(t)) return null;
    final v = double.tryParse(t);
    if (v == null || v < -2147483648 || v > 2147483647) return null;
    out.add(v.round());
  }
  return out;
}

bool _isPrintableSingleLine(String text) {
  for (final r in text.runes) {
    if (r < 32 || r == 127) return false;
  }
  return true;
}

String? _parseLabel(String tail) {
  var t = tail.trim();
  if (t.startsWith(':')) t = t.substring(1).trim();
  if (t.isEmpty) return '';
  if (t.length < 2 || (t[0] != '"' && t[0] != "'") || t[t.length - 1] != t[0]) {
    return null;
  }
  final text = unquoteCmdText(t).split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
  if (text.length > maxLabelChars || !_isPrintableSingleLine(text)) return null;
  return text;
}

String elementName(Map<String, dynamic> el) {
  for (final k in const ['title', 'label', 'placeholder', 'help', 'id']) {
    final v = el[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  return '';
}

List<String> elementNames(Map<String, dynamic> el) {
  final out = <String>[];
  for (final k in const ['title', 'label', 'placeholder', 'help', 'id']) {
    final v = el[k];
    if (v is String && v.trim().isNotEmpty) out.add(v.trim());
  }
  if (out.isEmpty && el['ancestor'] is String && (el['ancestor'] as String).trim().isNotEmpty) {
    out.add((el['ancestor'] as String).trim());
  }
  return out;
}

String elementRole(Map<String, dynamic> el) {
  final r = (el['role'] ?? '').toString();
  final stripped = r.startsWith('AX') ? r.substring(2) : r;
  final low = stripped.toLowerCase();
  return low.isEmpty ? 'element' : low;
}

String elementDescribe(Map<String, dynamic> el) {
  final name = elementName(el);
  if (name.isNotEmpty) {
    final clipped = name.length > 80 ? name.substring(0, 80) : name;
    return '${elementRole(el)} ${quoteCmdText(clipped)}';
  }
  final anc = el['ancestor'];
  if (anc is String && anc.trim().isNotEmpty) {
    final t = anc.trim();
    return '${elementRole(el)} in ${quoteCmdText(t.length > 80 ? t.substring(0, 80) : t)}';
  }
  return elementRole(el);
}

String elementDialog(Map<String, dynamic> el) {
  final d = el['dialog'];
  return d is String ? d.trim() : '';
}

Map<String, dynamic>? commandElement(SkydiveCommand cmd) =>
    (elementVerbs.contains(cmd.verb) || cmd.verb == 'el_point' || elementDrawVerbs.contains(cmd.verb))
        ? cmd.args['element'] as Map<String, dynamic>?
        : null;

String describeCommand(SkydiveCommand cmd) {
  final el = commandElement(cmd);
  if (el == null) return cmd.raw;
  return '${cmd.raw} (${elementDescribe(el)})';
}

int gridToPx(int value, int size) {
  final v = value.clamp(0, gridSize - 1);
  return ((v / gridSize) * size).floor().clamp(0, size - 1);
}

int gridLenToPx(int value, int size) {
  final v = value.clamp(0, gridSize);
  return ((v / gridSize) * size).round().clamp(1, size);
}

String formatCommand(SkydiveCommand cmd) {
  if (allDrawVerbs.contains(cmd.verb)) return formatDrawLine(cmd);
  final a = cmd.args;
  if (cmd.verb == 'move' || cmd.verb == 'double') {
    return '${cmd.verb} ${a['x']} ${a['y']}';
  }
  if (cmd.verb == 'click') {
    final count = a['count'] as int? ?? 1;
    final tail = ' ${a['button']}${count > 1 ? ' x$count' : ''}';
    return 'click ${a['x']} ${a['y']}$tail';
  }
  if (cmd.verb == 'drag') return 'drag ${a['x1']} ${a['y1']} ${a['x2']} ${a['y2']}';
  if (cmd.verb == 'scroll') return 'scroll ${a['x']} ${a['y']} ${a['dx']} ${a['dy']}';
  if (rectVerbs.contains(cmd.verb)) return '${cmd.verb} ${a['x']} ${a['y']} ${a['w']} ${a['h']}';
  if (cmd.verb == 'point_at') {
    final lbl = a['label'] as String? ?? '';
    return 'point ${a['x']} ${a['y']}${lbl.isNotEmpty ? ' ${quoteCmdText(lbl)}' : ''}';
  }
  return cmd.raw;
}

ParsedLine gridToFrame(SkydiveCommand cmd, int width, int height) {
  if (allDrawVerbs.contains(cmd.verb)) {
    return drawToFrame(cmd, width, height, gridToPx, gridLenToPx);
  }
  if (!coordVerbs.contains(cmd.verb)) return cmd;
  final a = Map<String, dynamic>.from(cmd.args);
  for (final pair in const [('x', 'y'), ('x1', 'y1'), ('x2', 'y2')]) {
    if (a.containsKey(pair.$1)) {
      a[pair.$1] = gridToPx(a[pair.$1] as int, width);
      a[pair.$2] = gridToPx(a[pair.$2] as int, height);
    }
  }
  if (rectVerbs.contains(cmd.verb)) {
    a['w'] = gridLenToPx(a['w'] as int, width);
    a['h'] = gridLenToPx(a['h'] as int, height);
  }
  final out = SkydiveCommand(
    verb: cmd.verb,
    args: a,
    raw: cmd.raw,
    index: cmd.index,
    source: cmd.raw,
  );
  out.raw = formatCommand(out);
  return out;
}

ParsedLine? _parseElementLine({
  required String verb,
  required String verbRaw,
  required String verbWord,
  required String rest,
  required String raw,
  required int index,
  Map<int, Map<String, dynamic>>? elements,
}) {
  RejectedLine bad(String reason) => RejectedLine(raw: raw, reason: reason, index: index);
  final m = _elementRe.firstMatch(rest);
  if (m == null) {
    final isCap = verbWord.isNotEmpty && verbWord[0].toUpperCase() == verbWord[0] &&
        verbWord[0].toLowerCase() != verbWord[0];
    return isCap ? null : bad('$verb needs #N (an element id from the table)');
  }
  final n = int.parse(m.group(1)!);
  var tail = m.group(2)!.trim();
  if (n < 1 || n > maxElementId) return bad('no element #$n in the table');

  late final String kind;
  String? text;
  String? label;
  if (verb == 'point') {
    label = _parseLabel(tail);
    if (label == null) return bad('point #N takes an optional quoted label');
    kind = 'el_point';
  } else if (verb == 'press' || verb == 'click') {
    if (verbRaw == 'rightclick' || verbRaw == 'right_click' || tail.isNotEmpty) {
      return bad('press #N takes no options');
    }
    kind = 'el_press';
  } else if (verb == 'focus') {
    if (tail.isNotEmpty) return bad('focus #N takes no options');
    kind = 'el_focus';
  } else {
    if (tail.startsWith(':')) tail = tail.substring(1).trim();
    if (tail.length < 2 || (tail[0] != '"' && tail[0] != "'") || tail[tail.length - 1] != tail[0]) {
      return bad('type #N needs quoted text: type #N "text"');
    }
    text = unquoteCmdText(tail);
    if (text.isEmpty) return bad('type needs text');
    if (text.length > maxTypeChars) return bad('type text longer than $maxTypeChars chars');
    kind = 'el_type';
  }

  if (elements == null) return bad('no element table this turn; use coordinates');
  final el = elements[n];
  if (el == null) return bad('no element #$n in the table');
  if (kind != 'el_focus' && kind != 'el_point' && el['enabled'] == false) {
    return bad('element #$n is disabled');
  }
  final args = <String, dynamic>{'el': n, 'element': el};
  late final String line;
  if (kind == 'el_point') {
    final fallback = elementName(el);
    args['label'] = label!.isNotEmpty
        ? label
        : (fallback.length > maxLabelChars ? fallback.substring(0, maxLabelChars) : fallback);
    line = 'point #$n${label.isNotEmpty ? ' ${quoteCmdText(label)}' : ''}';
  } else if (text == null) {
    line = '${kind == 'el_focus' ? 'focus' : 'press'} #$n';
  } else {
    args['text'] = text;
    line = 'type #$n ${quoteCmdText(text)}';
  }
  return SkydiveCommand(
    verb: kind,
    args: args,
    raw: line,
    index: index,
    source: raw != line ? raw : null,
  );
}

/// Parses a single command line; returns `null` for blank lines or prose.
ParsedLine? parseLine(
  String line, {
  int? width,
  int? height,
  int index = 0,
  Map<int, Map<String, dynamic>>? elements,
}) {
  final s = _cleanLine(line);
  if (s.isEmpty || s.startsWith('#') || s.startsWith('//')) return null;
  final m = _verbHeadRe.firstMatch(s);
  if (m == null) return null;
  final verbWord = m.group(1)!;
  final verbRaw = verbWord.toLowerCase();
  var verb = verbAliases[verbRaw] ?? verbRaw;
  var rest = m.group(2)!.trim();
  if (!allVerbs.contains(verb)) return null;
  final raw = s;

  RejectedLine bad(String reason) => RejectedLine(raw: raw, reason: reason, index: index);
  bool inBounds(int x, int y) {
    if (width == null || height == null) return x >= 0 && y >= 0;
    return x >= 0 && x < width && y >= 0 && y < height;
  }

  if (verb == 'ink') {
    final sub = _verbHeadRe.firstMatch(rest);
    final subWord = sub?.group(1)?.toLowerCase() ?? '';
    final subVerb = drawAliases[subWord] ?? subWord;
    if (!drawVerbs.contains(subVerb)) {
      final isCap = verbWord[0].toUpperCase() == verbWord[0] && verbWord[0].toLowerCase() != verbWord[0];
      return isCap ? null : bad('ink needs a shape: box, circle, arrow, line, pen, clear...');
    }
    verb = subVerb;
    rest = sub!.group(2)!.trim();
  }

  if (verb == 'focus' ||
      ((verb == 'press' || verb == 'click' || verb == 'type' || verb == 'point') &&
          rest.startsWith('#'))) {
    return _parseElementLine(
      verb: verb,
      verbRaw: verbRaw,
      verbWord: verbWord,
      rest: rest,
      raw: raw,
      index: index,
      elements: elements,
    );
  }

  if (verb == 'point' && RegExp(r'^-?\d').hasMatch(rest)) {
    final pm = _pointAtRe.firstMatch(rest);
    final xy = pm != null ? _parseNums([pm.group(1)!, pm.group(2)!], 2) : null;
    if (xy == null) return bad('point needs X Y: point X Y "label"');
    if (!inBounds(xy[0], xy[1])) return bad('point ${xy[0]},${xy[1]} outside screenshot');
    final label = _parseLabel(pm!.group(3)!);
    if (label == null) return bad('point X Y takes an optional quoted label');
    return SkydiveCommand(
      verb: 'point_at',
      args: {'x': xy[0], 'y': xy[1], 'label': label},
      raw: raw,
      index: index,
    );
  }

  if (drawVerbs.contains(verb)) {
    return parseDrawLine(
      verb: verb,
      verbWord: verbWord,
      rest: rest,
      raw: raw,
      index: index,
      inBounds: inBounds,
      width: width,
      height: height,
      elements: elements,
    );
  }

  if (stringVerbs.contains(verb)) {
    final quoted = rest.length >= 2 && (rest[0] == '"' || rest[0] == "'") && rest[rest.length - 1] == rest[0];
    final isCap = verbWord[0].toUpperCase() == verbWord[0] && verbWord[0].toLowerCase() != verbWord[0];
    if (!quoted && isCap) return null;
    if (rest.startsWith(':')) rest = rest.substring(1).trim();
    if (_unterminatedQuote(rest)) return bad('unterminated quoted string');
    final text = unquoteCmdText(rest);
    if (verb == 'type' && text.isEmpty) return bad('type needs text');
    if (verb == 'type' && text.length > maxTypeChars) {
      return bad('type text longer than $maxTypeChars chars');
    }
    if (verb == 'point' &&
        (text.trim().isEmpty || text.length > maxPointChars || !_isPrintableSingleLine(text))) {
      return bad('point needs one short instruction (1-$maxPointChars printable chars)');
    }
    if (verb == 'open') {
      if (text.trim().isEmpty || text.length > maxOpenChars || !_isPrintableSingleLine(text)) {
        return bad('open needs an app, folder or link');
      }
      final err = linkError(text);
      if (err != null) return bad(err);
    }
    return SkydiveCommand(verb: verb, args: {'text': text}, raw: raw, index: index);
  }

  final tokens = rest.split(RegExp(r'[\s,]+')).where((t) => t.isNotEmpty).toList();

  if (verb == 'move' || verb == 'double') {
    final xy = _parseNums(tokens, 2);
    if (xy == null) {
      return tokens.isNotEmpty && RegExp(r'^-?\d').hasMatch(tokens[0]) ? bad('$verb needs X Y') : null;
    }
    if (!inBounds(xy[0], xy[1])) return bad('point ${xy[0]},${xy[1]} outside screenshot');
    return SkydiveCommand(verb: verb, args: {'x': xy[0], 'y': xy[1]}, raw: raw, index: index);
  }

  if (verb == 'click') {
    final xy = _parseNums(tokens, 2);
    if (xy == null) {
      return tokens.isNotEmpty && RegExp(r'^-?\d').hasMatch(tokens[0]) ? bad('click needs X Y') : null;
    }
    if (!inBounds(xy[0], xy[1])) return bad('point ${xy[0]},${xy[1]} outside screenshot');
    var button = (verbRaw == 'rightclick' || verbRaw == 'right_click') ? 'right' : 'left';
    var count = 1;
    for (final t in tokens.sublist(2)) {
      final tl = t.toLowerCase();
      if (tl == 'left' || tl == 'right' || tl == 'middle') {
        button = tl;
      } else if (RegExp(r'^x[1-3]$').hasMatch(tl)) {
        count = int.parse(tl.substring(1));
      } else {
        return bad('unknown click option $t');
      }
    }
    return SkydiveCommand(
      verb: 'click',
      args: {'x': xy[0], 'y': xy[1], 'button': button, 'count': count},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'drag') {
    final v = _parseNums(tokens, 4);
    if (v == null) return bad('drag needs X1 Y1 X2 Y2');
    if (!inBounds(v[0], v[1]) || !inBounds(v[2], v[3])) return bad('drag point outside screenshot');
    return SkydiveCommand(
      verb: 'drag',
      args: {'x1': v[0], 'y1': v[1], 'x2': v[2], 'y2': v[3]},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'scroll') {
    final v = _parseNums(tokens, 4);
    if (v == null) return bad('scroll needs X Y DX DY');
    if (!inBounds(v[0], v[1])) return bad('scroll point outside screenshot');
    return SkydiveCommand(
      verb: 'scroll',
      args: {'x': v[0], 'y': v[1], 'dx': v[2], 'dy': v[3]},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'inspect') {
    final v = _parseNums(tokens, 4);
    if (v == null) return bad('inspect needs X Y W H');
    if (v[2] <= 0 || v[3] <= 0) return bad('inspect needs positive W H');
    return SkydiveCommand(
      verb: 'inspect',
      args: {'x': v[0], 'y': v[1], 'w': v[2], 'h': v[3]},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'copy') {
    final v = _parseNums(tokens, 4);
    if (v == null) return bad('copy needs X Y W H');
    if (v[2] < minCopyPx || v[3] < minCopyPx) return bad('copy needs W and H >= $minCopyPx');
    if (!inBounds(v[0], v[1])) return bad('copy region starts outside screenshot');
    return SkydiveCommand(
      verb: 'copy',
      args: {'x': v[0], 'y': v[1], 'w': v[2], 'h': v[3]},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'press') {
    if (tokens.isEmpty) return bad('press needs KEY[+KEY]');
    final combo = rest.contains('+')
        ? parseCombo(rest.replaceAll(' ', ''))
        : parseCombo(tokens[0]);
    if (combo == null) return bad('unknown key in $rest');
    return SkydiveCommand(verb: 'press', args: {'keys': combo}, raw: raw, index: index);
  }

  if (verb == 'hold' || verb == 'release') {
    if (tokens.isEmpty) return bad('$verb needs KEY');
    if (tokens[0].toLowerCase() == 'mouse') {
      final btn = tokens.length > 1 ? tokens[1].toLowerCase() : 'left';
      if (btn != 'left' && btn != 'right' && btn != 'middle') {
        return bad('unknown mouse button ${tokens[1]}');
      }
      return SkydiveCommand(
        verb: verb,
        args: {'key': 'mouse', 'button': btn, 'modifier': false},
        raw: raw,
        index: index,
      );
    }
    final key = normalizeKey(tokens[0]);
    if (key == null) {
      if (verb == 'release' && tokens[0].toLowerCase() == 'all') {
        return SkydiveCommand(verb: 'release', args: {'key': 'all'}, raw: raw, index: index);
      }
      return bad('unknown key ${tokens[0]}');
    }
    return SkydiveCommand(
      verb: verb,
      args: {'key': key, 'modifier': modifierKeys.contains(key)},
      raw: raw,
      index: index,
    );
  }

  if (verb == 'wait') {
    final v = _parseNums(tokens, 1);
    if (v == null) return bad('wait needs MS');
    if (v[0] < 0 || v[0] > maxWaitMs) return bad('wait must be 0-$maxWaitMs ms');
    return SkydiveCommand(verb: 'wait', args: {'ms': v[0]}, raw: raw, index: index);
  }

  if (verb == 'task') {
    final sp = rest.indexOf(' ');
    final sub = (sp >= 0 ? rest.substring(0, sp) : rest).toLowerCase();
    final tail = sp >= 0 ? rest.substring(sp + 1).trim() : '';
    if (sub == 'add') {
      if (_unterminatedQuote(tail)) return bad('unterminated quoted string');
      final text = unquoteCmdText(tail);
      if (text.isEmpty) return bad('task add needs text');
      return SkydiveCommand(verb: 'task', args: {'op': 'add', 'text': text}, raw: raw, index: index);
    }
    if (sub == 'activate' || sub == 'done') {
      final tid = tail.replaceAll('"', '').trim();
      if (!RegExp(r'^[0-9]{1,18}$').hasMatch(tid)) {
        return bad('task $sub needs a numeric ID');
      }
      return SkydiveCommand(verb: 'task', args: {'op': sub, 'id': int.parse(tid)}, raw: raw, index: index);
    }
    return bad('task needs add|activate|done');
  }

  return null;
}

/// Incremental line parser for streaming LLM outputs.
class LineParser {
  LineParser({
    this.width,
    this.height,
    this.space = spacePixels,
    this.elements,
  }) {
    if (space != spacePixels && space != spaceNorm1000) {
      throw ArgumentError('Unknown coordinate space $space');
    }
    if (space == spaceNorm1000 && (width == null || height == null || width! <= 0 || height! <= 0)) {
      throw ArgumentError('norm1000 requires positive frame width and height');
    }
  }

  final int? width;
  final int? height;
  final String space;
  final Map<int, Map<String, dynamic>>? elements;

  String _buffer = '';
  int count = 0;
  bool inFence = false;
  final List<String> prose = [];

  List<ParsedLine> feed(String chunk) {
    _buffer += chunk;
    final out = <ParsedLine>[];
    while (_buffer.contains('\n')) {
      final idx = _buffer.indexOf('\n');
      final line = _buffer.substring(0, idx);
      _buffer = _buffer.substring(idx + 1);
      out.addAll(_handleLine(line));
    }
    return out;
  }

  List<ParsedLine> flush() {
    final line = _buffer;
    _buffer = '';
    return line.trim().isNotEmpty ? _handleLine(line) : [];
  }

  List<ParsedLine> _handleLine(String line) {
    var current = line;
    final stripped = current.trim();
    if (stripped.startsWith('```')) {
      inFence = !inFence;
      final rest = stripped.replaceFirst(RegExp(r'^`+'), '').trim();
      if (rest.isEmpty ||
          (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(rest) && !allVerbs.contains(rest.toLowerCase()))) {
        return [];
      }
      current = rest;
    }
    ParsedLine? parsed;
    if (space == spaceNorm1000) {
      parsed = parseLine(
        current,
        width: gridSize + 1,
        height: gridSize + 1,
        index: count,
        elements: elements,
      );
      if (parsed is SkydiveCommand) {
        parsed = gridToFrame(parsed, width!, height!);
      }
    } else {
      parsed = parseLine(
        current,
        width: width,
        height: height,
        index: count,
        elements: elements,
      );
    }
    if (parsed == null) {
      if (stripped.isNotEmpty) prose.add(stripped);
      return [];
    }
    count++;
    return [parsed];
  }
}

List<ParsedLine> parseAllCommands(
  String text, {
  int? width,
  int? height,
  String space = spacePixels,
  Map<int, Map<String, dynamic>>? elements,
}) {
  final parser = LineParser(width: width, height: height, space: space, elements: elements);
  return [...parser.feed(text), ...parser.flush()];
}

String modelCoordinateSpace(String model) {
  final m = model.toLowerCase();
  final name = m.split('/').last;
  if (RegExp(r'^qwen3-vl(?:$|[:-])').hasMatch(name)) return spaceNorm1000;
  return m.contains('gemini') ? spaceNorm1000 : spacePixels;
}
