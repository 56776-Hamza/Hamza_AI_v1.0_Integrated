import 'dart:io';

import 'commands.dart';
import 'draw.dart';
import 'keys.dart';
import 'open_links.dart';

/// Instant commands matched locally in ~1ms with no model call.
const double repeatWindowS = 15.0;
const int notchPx = 120;
const int defaultNotches = 3;
const int maxNotches = 30;
const int maxInstantOpenChars = 60;
const double pageFraction = 0.85;
const int maxPages = 10;

final RegExp _taskyRe = RegExp(
  r'\b(and|then|in|into|on|onto|to|with|for|from|at|about|after|before|until|so|that|which|if)\b|[,;:!?]',
  caseSensitive: false,
);
final RegExp _articleRe = RegExp(r'^(a|an|the|my|some|this|that|new)\b', caseSensitive: false);
final RegExp _openNameRe = RegExp(r"^[\w .'&+~/-]+$");
final RegExp _politeRe = RegExp(
  r'^(?:please\s+|hey\s+(?:freefall|hamza|skydive)[,\s]+|(?:freefall|skydive)[,\s]+|can you\s+|could you\s+)+',
  caseSensitive: false,
);
final RegExp _pleaseSuffixRe = RegExp(r'\splease[.!]*$', caseSensitive: false);
final RegExp _scrollRe = RegExp(
  r'^scroll\s+(up|down)(?:\s+(?:by\s+)?(\d{1,3})(?:\s+(?:times|notches|steps|lines))?|\s+(a\s+(?:little\s+)?bit|a\s+little|a\s+lot|more))?$',
  caseSensitive: false,
);
const Map<String, int> _wordNums = {'a': 1, 'one': 1, '1': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5};
final RegExp _pageScrollRe = RegExp(
  r'^(?:scroll|go|move)\s+(up|down)\s+(?:by\s+)?(?:(half)\s+(?:a\s+|of\s+a\s+)?|(a|one|two|three|four|five|\d{1,2})\s+(?:full\s+|whole\s+|entire\s+)?)(?:page|screen)s?$',
  caseSensitive: false,
);
final RegExp _pageKeyRe = RegExp(r'^page\s+(up|down)$', caseSensitive: false);
final RegExp _anotherPageRe = RegExp(
  r'^(?:another|one\s+more|next)\s+(?:full\s+)?(?:page|screen)$|^another(?:\s+one)?$',
  caseSensitive: false,
);
final RegExp _tabRe = RegExp(r'^(?:(?:go|switch)\s+to\s+)?(?:the\s+)?(next|previous|prev)\s+tab$', caseSensitive: false);
final RegExp _zoomRe = RegExp(r'^zoom\s+(in|out)$', caseSensitive: false);
final RegExp _clickRe = RegExp(r'^(?:(double|right)[\s-]+)?click(?:\s+(?:here|there|it|that))?$', caseSensitive: false);
final RegExp _repeatRe = RegExp(
  r'^(?:(again|once\s+more|one\s+more\s+time|keep\s+going|keep\s+scrolling|scroll\s+more|more)|((?:a\s+)?(?:little|tiny|bit|wee)(?:\s+bit)?\s+more))$',
  caseSensitive: false,
);

final RegExp _findShortcutRe = RegExp(
  r'^(?:find|find\s+(?:on|in)\s+(?:this\s+|the\s+)?page|(?:open|show)\s+(?:the\s+)?find(?:\s+bar)?|search\s+(?:on\s+)?(?:this|the)\s+page|abr[ea]\s+(?:la\s+)?barra\s+de\s+b[uú]squeda|buscar\s+en\s+(?:la|esta)\s+p[aá]gina)$',
  caseSensitive: false,
);
final RegExp _backShortcutRe = RegExp(
  r'^(?:(?:go\s+)?back|go\s+back\s+a\s+page|(?:ir\s+)?atr[aá]s|vuelve\s+atr[aá]s|volver(?:\s+atr[aá]s)?|regresar)$',
  caseSensitive: false,
);
final RegExp _forwardShortcutRe = RegExp(r'^(?:go\s+forward|(?:ir\s+)?adelante|avanzar)$', caseSensitive: false);
final RegExp _reloadShortcutRe = RegExp(
  r'^(?:(?:reload|refresh)(?:\s+(?:the|this)\s+page)?|(?:recarga|recargar|actualiza|actualizar)(?:\s+(?:la|esta)\s+p[aá]gina)?)$',
  caseSensitive: false,
);
final RegExp _newTabShortcutRe = RegExp(
  r'^(?:(?:open\s+)?(?:a\s+)?new\s+tab|(?:abr[ea]\s+)?(?:una\s+)?nueva\s+pesta[nñ]a)$',
  caseSensitive: false,
);
final RegExp _undoShortcutRe = RegExp(r'^(?:undo(?:\s+(?:that|it|this))?|deshac(?:er|e)(?:\s+eso)?)$', caseSensitive: false);

const Set<String> _browserNames = {
  'chrome', 'msedge', 'edge', 'arc', 'orion', 'zen', 'zen browser', 'duckduckgo',
  'librewolf', 'waterfox', 'floorp', 'vivaldi', 'sigmaos', 'dia', 'comet',
  'thorium', 'yandex', 'whale', 'naver whale', 'epiphany', 'gnome web', 'konqueror',
};
final RegExp _browserFamilyRe = RegExp(
  r'^(?:google\s+chrome|chromium|microsoft\s+edge|mozilla\s+firefox|firefox|safari|brave(?:\s+browser)?|opera)(?:\s.*)?$',
);

bool isBrowserApp(String? app) {
  if (app == null) return false;
  final name = app.trim().toLowerCase().replaceFirst(RegExp(r'\.exe$'), '').trim();
  return _browserNames.contains(name) || _browserFamilyRe.hasMatch(name);
}

class InstantIntent {
  const InstantIntent({
    required this.kind,
    this.text = '',
    this.keys = const [],
    this.dx = 0,
    this.dy = 0,
    this.button = 'left',
    this.count = 1,
    this.scale = 1.0,
    this.pages = 0.0,
  });

  final String kind; // open | scroll | press | click | type | repeat
  final String text;
  final List<String> keys;
  final int dx;
  final int dy;
  final String button;
  final int count;
  final double scale;
  final double pages;
}

class InstantError implements Exception {
  const InstantError(this.message);
  final String message;
  @override
  String toString() => message;
}

String? _extractQuoted(String s) {
  final t = s.trim();
  if (t.length >= 2 &&
      ((t[0] == '"' && t[t.length - 1] == '"') ||
          (t[0] == "'" && t[t.length - 1] == "'") ||
          (t[0] == '\u201C' && t[t.length - 1] == '\u201D'))) {
    return t.substring(1, t.length - 1);
  }
  return null;
}

List<String> _shortcutKeys(String name, bool mac) {
  if (name == 'back') return mac ? ['cmd', '['] : ['option', 'left'];
  if (name == 'forward') return mac ? ['cmd', ']'] : ['option', 'right'];
  final key = {'find': 'f', 'reload': 'r', 'new_tab': 't', 'undo': 'z'}[name]!;
  return [mac ? 'cmd' : 'control', key];
}

/// Attempts to match a user utterance as an instant command; returns `null` if it needs the LLM.
InstantIntent? matchInstantCommand(
  String text, {
  (double t, int dx, int dy)? lastScroll,
  double? now,
  bool? isMac,
  String? app,
}) {
  final mac = isMac ?? Platform.isMacOS;
  if (text.trim().contains('\n') || text.length > maxTypeChars + 16) return null;

  var request = text.trim().replaceFirst(_politeRe, '');
  final pleaseMatch = _pleaseSuffixRe.firstMatch(request);
  if (pleaseMatch != null) {
    request = request.substring(0, pleaseMatch.start).trimRight();
    if (request.endsWith(',')) request = request.substring(0, request.length - 1);
  }

  final openMatch = RegExp(r'^open\s+(.+)$', caseSensitive: false).firstMatch(request);
  if (openMatch != null) {
    final restOpen = openMatch.group(1)!;
    final q = _extractQuoted(restOpen);
    if (q != null || !RegExp(r'\s').hasMatch(restOpen)) {
      var link = instantLink(q ?? restOpen);
      if (q == null &&
          restOpen.endsWith('.') &&
          !RegExp(r'[/#?]').hasMatch(restOpen) &&
          (link == null || !link.startsWith('https://'))) {
        final retry = instantLink(restOpen.substring(0, restOpen.length - 1));
        if (retry != null && retry.startsWith('https://')) link = retry;
      }
      if (link != null) return InstantIntent(kind: 'open', text: link);
    }
  }

  final s = request.replaceAll('\u2019', "'").replaceFirst(RegExp(r'[ .!]+$'), '').trim();
  if (s.isEmpty) return null;
  final low = s.toLowerCase();
  final verbMatch = RegExp(r'^(\S+)(?:\s+(.*))?$', dotAll: true).firstMatch(s);
  if (verbMatch == null) return null;
  final verb = verbMatch.group(1)!.toLowerCase();
  final rest = (verbMatch.group(2) ?? '').trim();

  if (!RegExp(r'["\x27\u201C\u201D\u2018«»]').hasMatch(s)) {
    String? shortcut;
    if (_findShortcutRe.hasMatch(low)) shortcut = 'find';
    if (_backShortcutRe.hasMatch(low)) shortcut = 'back';
    if (_forwardShortcutRe.hasMatch(low)) shortcut = 'forward';
    if (_reloadShortcutRe.hasMatch(low)) shortcut = 'reload';
    if (_newTabShortcutRe.hasMatch(low)) shortcut = 'new_tab';
    if (_undoShortcutRe.hasMatch(low)) shortcut = 'undo';
    if (shortcut != null) {
      if (shortcut != 'undo' && !isBrowserApp(app)) return null;
      return InstantIntent(kind: 'press', keys: _shortcutKeys(shortcut, mac));
    }
  }

  if (verb == 'open' && rest.isNotEmpty) {
    final quoted = _extractQuoted(rest);
    final name = quoted ?? rest;
    if (name.length > maxInstantOpenChars) return null;
    if (quoted == null && (_taskyRe.hasMatch(name) || _articleRe.hasMatch(name))) return null;
    if (quoted == null && !_openNameRe.hasMatch(name)) return null;
    return InstantIntent(kind: 'open', text: name);
  }

  if (verb == 'scroll' || verb == 'go' || verb == 'move' || verb == 'page') {
    final pm = _pageScrollRe.firstMatch(s);
    if (pm != null) {
      final dir = pm.group(1)!.toLowerCase();
      final double pages = pm.group(2) != null
          ? 0.5
          : (_wordNums[pm.group(3)!.toLowerCase()] ?? int.parse(pm.group(3)!)).toDouble();
      if (pages < 0.5 || pages > maxPages) return null;
      return InstantIntent(kind: 'scroll', pages: dir == 'down' ? pages : -pages);
    }
    final pk = _pageKeyRe.firstMatch(s);
    if (pk != null) {
      return InstantIntent(kind: 'scroll', pages: pk.group(1)!.toLowerCase() == 'down' ? 1.0 : -1.0);
    }
  }

  if (_anotherPageRe.hasMatch(low)) {
    if (lastScroll != null && now != null && (now - lastScroll.$1) <= repeatWindowS) {
      return const InstantIntent(kind: 'repeat', scale: 1.0);
    }
    return const InstantIntent(kind: 'scroll', pages: 1.0);
  }

  final sm = _scrollRe.firstMatch(s);
  if (sm != null) {
    final dir = sm.group(1)!.toLowerCase();
    final nStr = sm.group(2);
    final amt = sm.group(3);
    var notches = defaultNotches;
    if (nStr != null) {
      notches = int.parse(nStr);
      if (notches < 1 || notches > maxNotches) return null;
    } else if (amt != null) {
      notches = amt.toLowerCase().contains('lot') ? 6 : 1;
    }
    return InstantIntent(kind: 'scroll', dy: dir == 'down' ? notches * notchPx : -notches * notchPx);
  }

  final tm = _tabRe.firstMatch(s);
  if (tm != null) {
    final keys = tm.group(1)!.toLowerCase() == 'next'
        ? ['control', 'tab']
        : ['control', 'shift', 'tab'];
    return InstantIntent(kind: 'press', keys: keys);
  }

  final zm = _zoomRe.firstMatch(s);
  if (zm != null) {
    return InstantIntent(
      kind: 'press',
      keys: [mac ? 'cmd' : 'control', zm.group(1)!.toLowerCase() == 'in' ? '=' : '-'],
    );
  }

  if (verb == 'press' && rest.isNotEmpty) {
    final combo = parseCombo(rest, isWindows: !mac);
    if (combo != null) return InstantIntent(kind: 'press', keys: combo);
    return null;
  }

  final cm = _clickRe.firstMatch(s);
  if (cm != null) {
    final mod = (cm.group(1) ?? '').toLowerCase();
    if (mod == 'double') return const InstantIntent(kind: 'click', count: 2);
    if (mod == 'right') return const InstantIntent(kind: 'click', button: 'right');
    return const InstantIntent(kind: 'click');
  }

  if (verb == 'type' && rest.isNotEmpty) {
    final payload = _extractQuoted(rest) ?? rest;
    if (payload.isEmpty || payload.length > maxTypeChars) return null;
    return InstantIntent(kind: 'type', text: payload);
  }

  final rm = _repeatRe.firstMatch(s);
  if (rm != null && lastScroll != null && now != null && (now - lastScroll.$1) <= repeatWindowS) {
    return InstantIntent(kind: 'repeat', scale: rm.group(2) != null ? 0.5 : 1.0);
  }

  return null;
}

/// Converts an [InstantIntent] into canonical command lines ready for the Safety Gate & Executor.
List<String> planInstantIntent(
  InstantIntent intent, {
  required int frameWidth,
  required int frameHeight,
  int? pointerX,
  int? pointerY,
  (double t, int dx, int dy)? lastScroll,
}) {
  final cx = (pointerX ?? (frameWidth ~/ 2)).clamp(0, frameWidth - 1);
  final cy = (pointerY ?? (frameHeight ~/ 2)).clamp(0, frameHeight - 1);

  switch (intent.kind) {
    case 'open':
      final err = linkError(intent.text);
      if (err != null) throw InstantError(err);
      return ['open ${quoteCmdText(intent.text)}'];
    case 'press':
      return ['press ${intent.keys.join('+')}'];
    case 'type':
      return ['type ${quoteCmdText(intent.text)}'];
    case 'click':
      if (intent.count == 2) return ['double $cx $cy'];
      final btn = intent.button == 'left' ? '' : ' ${intent.button}';
      return ['click $cx $cy$btn'];
    case 'scroll':
      var dy = intent.dy;
      if (intent.pages != 0.0) {
        final raw = (intent.pages * frameHeight * pageFraction).round();
        dy = raw == 0 ? (intent.pages > 0 ? 1 : -1) : raw;
      }
      return ['scroll $cx $cy ${intent.dx} $dy'];
    case 'repeat':
      if (lastScroll == null) throw const InstantError('nothing to repeat');
      var dx = (lastScroll.$2 * intent.scale).round();
      var dy = (lastScroll.$3 * intent.scale).round();
      if (dx == 0 && lastScroll.$2 != 0) dx = lastScroll.$2 > 0 ? 1 : -1;
      if (dy == 0 && lastScroll.$3 != 0) dy = lastScroll.$3 > 0 ? 1 : -1;
      return ['scroll $cx $cy $dx $dy'];
    default:
      throw InstantError('Unknown instant intent ${intent.kind}');
  }
}
