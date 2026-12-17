import 'dart:io';

import 'commands.dart';
import 'decider.dart';
import 'types.dart';

/// Multi-layer safety gate validating every command before execution.
///
/// Order of checks:
/// 1. Mode enforcement (Guide mode refuses all mutating input).
/// 2. Hard deny rules (destructive Unix/Windows commands, curl|sh, PowerShell -EncodedCommand).
/// 3. Always-confirm rules (quit/close combos, Shift+Delete, Win+R/L, send chords, newlines in `type`).
/// 4. Element name/dialog risk floor & local heuristic risk classifier.
final RegExp _unixDenyRe = RegExp(
  r'(rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r|\bsudo\b|\bmkfs\b|\bdd\s+if=|:\(\)\s*\{|'
  r'\b(?:curl|wget)\b[^\r\n]*?(?:\||>\()\s*(?:(?:ba|z|da|k|a|c|tc|mk|ya)?sh|fish|python[0-9.]*|perl|ruby|node|powershell|pwsh)\b|'
  r'\bdiskutil\s+erase|csrutil\s+disable)',
  caseSensitive: false,
  multiLine: true,
);

final RegExp _windowsDenyRe = RegExp(
  r'(?:^|[;&|({\x27\r\n"]|\b(?:cmd|powershell|pwsh)(?:\.exe)?\b[^\r\n]*?)\s*'
  r'(?:[a-z]:[^\s;&|(){}<>\x27":]*[\\/])?'
  r'(?:(?:del|erase|rd|rmdir|deltree|diskpart|shutdown|taskkill|bcdedit|cipher\s+/w|'
  r'remove-item|ri|rm|clear-disk|initialize-disk|format-volume|remove-partition|'
  r'remove-volume|stop-computer|restart-computer|stop-process|invoke-expression|iex)(?:\.exe)?(?=[\s/;"\x27]|$)|'
  r'(?:invoke-expression|iex)\s*\(|\[scriptblock\]::create\s*\(|'
  r'format(?:\.com|\.exe)?\s+(?:[a-z]:|/)|sc(?:\.exe)?\s+delete\b|'
  r'reg(?:\.exe)?\s+(?:delete|import|restore)\b|vssadmin(?:\.exe)?\s+delete\b|'
  r'wmic(?:\.exe)?\s+shadowcopy\b[^\r\n]*?\bdelete\b|'
  r'(?:powershell|pwsh)(?:\.exe)?[^\r\n]*?\s[-/]e(?:c|n(?:c(?:o(?:d(?:ed?\w*)?)?)?)?)?(?=[\s\x27",])|'
  r'(?:set|add)-mppreference\b[^\r\n]*?\s[-/](?:d\w*|exclusion\w*))',
  caseSensitive: false,
  multiLine: true,
);

final RegExp _caretRe = RegExp(r'(?<!["\x27/])\^');

bool isDeniedShellText(String text) {
  if (_unixDenyRe.hasMatch(text)) return true;
  if (_windowsDenyRe.hasMatch(text)) return true;
  if (text.contains('^')) {
    final unescaped = text.replaceAll(_caretRe, '');
    if (_windowsDenyRe.hasMatch(unescaped)) return true;
  }
  return false;
}

const Set<String> _lineBreakChars = {
  '\n', '\r', '\x03', '\x0b', '\x0c', '\x1c', '\x1d', '\x1e', '\x85', '\u2028', '\u2029',
};

bool hasLineBreak(String text) => text.split('').any(_lineBreakChars.contains);

bool _containsCombo(Set<String> pressed, List<Set<String>> combos) =>
    combos.any((combo) => combo.every(pressed.contains));

const List<Set<String>> _closeCombosMac = [
  {'cmd', 'q'},
  {'cmd', 'w'},
];
const List<Set<String>> _closeCombosWin = [
  {'option', 'f4'},
  {'control', 'f4'},
  {'control', 'w'},
  {'control', 'q'},
];
const List<Set<String>> _winSystemCombos = [
  {'cmd', 'r'},
  {'cmd', 'l'},
];
const List<Set<String>> _winDeleteCombos = [
  {'shift', 'forwarddelete'},
];
const List<Set<String>> _macDeleteCombos = [
  {'cmd', 'delete'},
];

/// Evaluates whether [cmd] may execute automatically, requires user confirmation, or is denied.
class SafetyGate {
  SafetyGate({
    this.confirmations = true,
    this.fastPath = true,
    this.riskThreshold = 0.5,
  });

  bool confirmations;
  bool fastPath;
  final double riskThreshold;

  SafetyDecision check(
    SkydiveCommand cmd, {
    required SkydiveMode mode,
    String? focusedApp,
    Map<String, dynamic>? targetElement,
    bool? isWindows,
  }) {
    final win = isWindows ?? Platform.isWindows;

    // 1. Guide mode refuses every mutating action in code.
    if (mode == SkydiveMode.guide && !guideVerbs.contains(cmd.verb)) {
      return const SafetyDecision(
        verdict: SafetyVerdict.deny,
        reason: 'Guide mode never clicks, types, or opens apps',
        risk: 1.0,
        rule: 'guide_mode',
      );
    }

    // Non-mutating verbs (say, done, note, task, wait, inspect, draw shapes) are always allowed.
    if (!mutatingVerbs.contains(cmd.verb)) {
      return const SafetyDecision(verdict: SafetyVerdict.allow, reason: 'non-mutating');
    }

    // 2. Hard deny rules on typed text.
    if (cmd.verb == 'type' || cmd.verb == 'el_type') {
      final text = (cmd.args['text'] as String?) ?? '';
      if (isDeniedShellText(text)) {
        return const SafetyDecision(
          verdict: SafetyVerdict.deny,
          reason: 'destructive or obfuscated shell command is blocked',
          risk: 1.0,
          rule: 'deny_text',
        );
      }
      if (hasLineBreak(text)) {
        return _maybeConfirm(
          'typing a line break can submit a form or send a message',
          0.75,
          'type_newline',
        );
      }
    }

    // 3. Always-confirm key combos (quit, close, permanent delete, Win+R/L, send chords).
    if (cmd.verb == 'press') {
      final keys = ((cmd.args['keys'] as List<dynamic>?) ?? []).cast<String>().toSet();
      final closeCombos = win ? _closeCombosWin : _closeCombosMac;
      if (_containsCombo(keys, closeCombos)) {
        // Quit/close always confirms even when confirmations are toggled off.
        return const SafetyDecision(
          verdict: SafetyVerdict.confirm,
          reason: 'quits an app or closes a window/tab',
          risk: 0.9,
          rule: 'close_combo',
        );
      }
      if (win && _containsCombo(keys, _winSystemCombos)) {
        return _maybeConfirm('opens Windows Run or locks the PC', 0.85, 'win_system_combo');
      }
      if (_containsCombo(keys, win ? _winDeleteCombos : _macDeleteCombos)) {
        return _maybeConfirm('deletes the selected item', 0.9, 'delete_combo');
      }
      final sendModifier = win ? 'control' : 'cmd';
      if (keys.contains(sendModifier) && keys.contains('return')) {
        return _maybeConfirm('shortcut can send a message or submit a form', 0.8, 'send_combo');
      }
    }

    // 4. Fast path for ordinary text fields with non-risky labels and single-line safe text.
    final el = targetElement ?? commandElement(cmd);
    if (fastPath && (cmd.verb == 'el_press' || cmd.verb == 'el_type') && el != null) {
      final role = elementRole(el);
      final names = elementNames(el);
      final dialog = elementDialog(el);
      if ((role == 'textfield' || role == 'searchfield') &&
          names.isNotEmpty &&
          dialog.isEmpty &&
          !names.any(isRiskyText)) {
        if (cmd.verb == 'el_press' ||
            (cmd.verb == 'el_type' && !isRiskyText((cmd.args['text'] as String?) ?? ''))) {
          return const SafetyDecision(
            verdict: SafetyVerdict.allow,
            reason: 'fast path: plain named text field',
            source: 'fast_path',
          );
        }
      }
    }

    // 5. Element name & dialog risk floor + local risk classifier.
    if (el != null) {
      final names = elementNames(el);
      if (names.any(isRiskyText)) {
        return _maybeConfirm(
          'target element ${elementDescribe(el)} has a risky action label',
          0.9,
          'element_risk_floor',
        );
      }
      final dialog = elementDialog(el);
      if (dialog.isNotEmpty && isRiskyText(dialog) && !names.any(isSafeBackOutButton)) {
        return _maybeConfirm(
          'action inside risky dialog: "$dialog"',
          0.85,
          'dialog_risk_floor',
        );
      }
    }

    // Scroll, move, hold/release modifier, and open are low-risk unless text itself is risky.
    if (cmd.verb == 'scroll' || cmd.verb == 'move' || cmd.verb == 'open') {
      return const SafetyDecision(verdict: SafetyVerdict.allow, reason: 'navigation/open');
    }

    final inspectText = [
      cmd.raw,
      if (focusedApp != null) focusedApp,
      if (cmd.args['text'] is String) cmd.args['text'] as String,
    ].join(' ');
    final (risk, reason) = evaluateLocalRisk(inspectText);
    if (risk >= riskThreshold) {
      return _maybeConfirm(reason, risk, 'local_decider');
    }
    return SafetyDecision(verdict: SafetyVerdict.allow, reason: reason, risk: risk);
  }

  SafetyDecision _maybeConfirm(String reason, double risk, String rule) {
    if (!confirmations) {
      return SafetyDecision(
        verdict: SafetyVerdict.allow,
        reason: '$reason (confirmations off)',
        risk: risk,
        rule: rule,
      );
    }
    return SafetyDecision(
      verdict: SafetyVerdict.confirm,
      reason: reason,
      risk: risk,
      rule: rule,
    );
  }
}

/// Process-wide single-agent acting lock backed by an exclusive file lock.
class ActingLock {
  RandomAccessFile? _raf;

  Future<void> acquire(String lockFilePath) async {
    final file = File(lockFilePath);
    await file.parent.create(recursive: true);
    final raf = await file.open(mode: FileMode.write);
    try {
      await raf.lock(FileLock.exclusive);
      _raf = raf;
    } catch (_) {
      await raf.close();
      throw StateError(
        'Another Skydive agent is currently acting on this computer. Stop it first before starting another live run.',
      );
    }
  }

  Future<void> release() async {
    final raf = _raf;
    _raf = null;
    if (raf != null) {
      try {
        await raf.unlock();
      } catch (_) {}
      try {
        await raf.close();
      } catch (_) {}
    }
  }
}
