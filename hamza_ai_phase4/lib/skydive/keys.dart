import 'dart:io';

/// Canonical key names, aliases, and Windows virtual-key mappings.
const Map<String, int> keyCodes = {
  // letters
  'a': 0, 's': 1, 'd': 2, 'f': 3, 'h': 4, 'g': 5, 'z': 6, 'x': 7, 'c': 8,
  'v': 9, 'b': 11, 'q': 12, 'w': 13, 'e': 14, 'r': 15, 'y': 16, 't': 17,
  'o': 31, 'u': 32, 'i': 34, 'p': 35, 'l': 37, 'j': 38, 'k': 40, 'n': 45,
  'm': 46,
  // digits
  '1': 18, '2': 19, '3': 20, '4': 21, '6': 22, '5': 23, '9': 25, '7': 26,
  '8': 28, '0': 29,
  // punctuation
  '=': 24, '+': 24, '-': 27, ']': 30, '[': 33, "'": 39, ';': 41, '\\': 42,
  ',': 43, '/': 44, '.': 47, '`': 50,
  // named keys
  'return': 36, 'tab': 48, 'space': 49, 'delete': 51, 'escape': 53,
  'forwarddelete': 117, 'home': 115, 'end': 119, 'pageup': 116, 'pagedown': 121,
  'left': 123, 'right': 124, 'down': 125, 'up': 126, 'help': 114,
  'capslock': 57,
  'f1': 122, 'f2': 120, 'f3': 99, 'f4': 118, 'f5': 96, 'f6': 97,
  'f7': 98, 'f8': 100, 'f9': 101, 'f10': 109, 'f11': 103, 'f12': 111,
  'volumeup': 72, 'volumedown': 73, 'mute': 74,
  // modifiers
  'cmd': 55, 'shift': 56, 'option': 58, 'control': 59, 'fn': 63,
  'rightcmd': 54, 'rightshift': 60, 'rightoption': 61, 'rightcontrol': 62,
};

const Map<String, String> keyAliases = {
  'command': 'cmd',
  'meta': 'cmd',
  'super': 'cmd',
  'win': 'cmd',
  '⌘': 'cmd',
  'rightwin': 'rightcmd',
  'rightalt': 'rightoption',
  'rightctrl': 'rightcontrol',
  'alt': 'option',
  'opt': 'option',
  '⌥': 'option',
  'ctrl': 'control',
  'ctl': 'control',
  '⌃': 'control',
  '⇧': 'shift',
  'enter': 'return',
  'ret': 'return',
  '↩': 'return',
  'esc': 'escape',
  'backspace': 'delete',
  'bksp': 'delete',
  'del': 'forwarddelete',
  'pgup': 'pageup',
  'pgdn': 'pagedown',
  'page_up': 'pageup',
  'page_down': 'pagedown',
  'arrowleft': 'left',
  'arrowright': 'right',
  'arrowup': 'up',
  'arrowdown': 'down',
  'spacebar': 'space',
  'minus': '-',
  'equal': '=',
  'equals': '=',
  'comma': ',',
  'period': '.',
  'slash': '/',
  'backslash': '\\',
  'semicolon': ';',
  'quote': "'",
  'backtick': '`',
  'grave': '`',
  'plus': '+',
};

const Map<String, int> modifierFlags = {
  'shift': 0x00020000,
  'control': 0x00040000,
  'option': 0x00080000,
  'cmd': 0x00100000,
  'fn': 0x00800000,
  'rightshift': 0x00020000,
  'rightcontrol': 0x00040000,
  'rightoption': 0x00080000,
  'rightcmd': 0x00100000,
};

final Set<String> modifierKeys = modifierFlags.keys.toSet();

/// Windows Virtual-Key (VK_*) codes keyed by canonical key name.
final Map<String, int> windowsVkNames = () {
  final map = <String, int>{
    '=': 0xBB, '+': 0xBB, '-': 0xBD, '[': 0xDB, ']': 0xDD, "'": 0xDE,
    ';': 0xBA, '\\': 0xDC, ',': 0xBC, '/': 0xBF, '.': 0xBE, '`': 0xC0,
    'return': 0x0D, 'tab': 0x09, 'space': 0x20, 'delete': 0x08,
    'escape': 0x1B, 'forwarddelete': 0x2E, 'home': 0x24, 'end': 0x23,
    'pageup': 0x21, 'pagedown': 0x22, 'left': 0x25, 'up': 0x26,
    'right': 0x27, 'down': 0x28, 'help': 0x2F, 'capslock': 0x14,
    'f1': 0x70, 'f2': 0x71, 'f3': 0x72, 'f4': 0x73, 'f5': 0x74, 'f6': 0x75,
    'f7': 0x76, 'f8': 0x77, 'f9': 0x78, 'f10': 0x79, 'f11': 0x7A, 'f12': 0x7B,
    'volumeup': 0xAF, 'volumedown': 0xAE, 'mute': 0xAD,
    'cmd': 0x5B, 'shift': 0xA0, 'option': 0xA4, 'control': 0xA2,
    'rightcmd': 0x5C, 'rightshift': 0xA1, 'rightoption': 0xA5, 'rightcontrol': 0xA3,
  };
  for (var c = 97; c <= 122; c++) {
    final ch = String.fromCharCode(c);
    map[ch] = ch.toUpperCase().codeUnitAt(0);
  }
  for (var c = 48; c <= 57; c++) {
    final ch = String.fromCharCode(c);
    map[ch] = c;
  }
  return map;
}();

const Set<int> windowsExtendedVks = {
  0x2D, 0x2E, 0x24, 0x23, 0x21, 0x22, 0x25, 0x26, 0x27, 0x28, 0x90, 0x2C,
  0x91, 0x5B, 0x5C, 0xA3, 0xA5,
};

/// Returns the canonical key name, or `null` if unknown.
String? normalizeKey(String name, {bool? isWindows}) {
  final k = name.trim().toLowerCase();
  if (k.isEmpty) return null;
  if (k.length == 1 && keyCodes.containsKey(k)) return k;
  final win = isWindows ?? Platform.isWindows;
  if (win && k == 'delete') return 'forwarddelete';
  final mapped = keyAliases[k] ?? k;
  return keyCodes.containsKey(mapped) ? mapped : null;
}

/// Parses `"ctrl+shift+t"` into `["control", "shift", "t"]`, or `null` if invalid.
List<String>? parseCombo(String combo, {bool? isWindows}) {
  final text = combo.trim();
  if (text.isEmpty || text == '+') return null;
  var parts = text.replaceAll(' ', '').split('+');
  if (parts.isNotEmpty && parts.last.isEmpty && text.endsWith('++')) {
    parts = [...parts.sublist(0, parts.length - 2), '+'];
  }
  final keys = <String>[];
  for (final p in parts) {
    if (p.isEmpty) return null;
    final n = normalizeKey(p, isWindows: isWindows);
    if (n == null) return null;
    keys.add(n);
  }
  return keys.isEmpty ? null : keys;
}

int flagsFor(Iterable<String> keys) {
  var f = 0;
  for (final k in keys) {
    f |= modifierFlags[k] ?? 0;
  }
  return f;
}
