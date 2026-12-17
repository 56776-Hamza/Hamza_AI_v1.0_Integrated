import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hamza_ai/services/local_model_discovery.dart';
import 'package:hamza_ai/skydive/capture_and_png.dart';
import 'package:hamza_ai/skydive/commands.dart';
import 'package:hamza_ai/skydive/decider.dart';
import 'package:hamza_ai/skydive/draw.dart';
import 'package:hamza_ai/skydive/instant.dart';
import 'package:hamza_ai/skydive/keys.dart';
import 'package:hamza_ai/skydive/open_links.dart';
import 'package:hamza_ai/skydive/redact.dart';
import 'package:hamza_ai/skydive/safety_gate.dart';
import 'package:hamza_ai/skydive/stream_guard.dart';
import 'package:hamza_ai/skydive/types.dart';
import 'package:hamza_ai/skydive/win32_platform.dart';

void main() {
  group('Commands & Draw Parser', () {
    test('parses lenient command formats and aliases', () {
      final cmds = parseAllCommands(
        '```text\n'
        '1. click(120, 240)\n'
        '- rightclick 300 400\n'
        'type "hello world"\n'
        'press ctrl+shift+t\n'
        'done "finished"\n'
        '```\n',
        width: 1280,
        height: 720,
      );
      expect(cmds.length, 5);
      expect((cmds[0] as SkydiveCommand).verb, 'click');
      expect((cmds[1] as SkydiveCommand).args['button'], 'right');
      expect((cmds[2] as SkydiveCommand).args['text'], 'hello world');
      expect((cmds[3] as SkydiveCommand).args['keys'], ['control', 'shift', 't']);
      expect((cmds[4] as SkydiveCommand).verb, 'done');
    });

    test('converts norm1000 coordinates to frame pixels', () {
      final parser = LineParser(width: 1280, height: 720, space: spaceNorm1000);
      final res = [...parser.feed('click 500 500\nbox 100 100 200 200 "Hi" color=cyan\n'), ...parser.flush()];
      final click = res[0] as SkydiveCommand;
      final box = res[1] as SkydiveCommand;
      expect(click.args['x'], 640);
      expect(click.args['y'], 360);
      expect(box.args['x'], 128);
      expect(box.args['y'], 72);
      expect(box.args['w'], 256);
      expect(box.args['h'], 144);
    });

    test('rejects draw text that asks for password', () {
      final res = parseLine('card 100 100 "Please enter your password"', width: 1280, height: 720);
      expect(res, isA<RejectedLine>());
    });

    test('enforces DrawBudget limits', () {
      final budget = DrawBudget(perTurn: 2, maxKept: 1);
      final c1 = parseLine('box 10 10 50 50 keep @a', width: 1280, height: 720) as SkydiveCommand;
      final c2 = parseLine('box 20 20 50 50 keep @b', width: 1280, height: 720) as SkydiveCommand;
      expect(budget.check(c1, 1.0), isNull);
      expect(budget.check(c2, 1.1), isNotNull);
    });
  });

  group('Instant Commands & Open Links', () {
    test('matches instant scroll, open, tab, and repeat commands', () {
      final s1 = matchInstantCommand('scroll down 2', isMac: false);
      expect(s1?.kind, 'scroll');
      expect(s1?.dy, 240);

      final s2 = matchInstantCommand('open github.com', isMac: false);
      expect(s2?.kind, 'open');
      expect(s2?.text, 'https://github.com');

      final s3 = matchInstantCommand('find on this page', isMac: false, app: 'chrome.exe');
      expect(s3?.kind, 'press');
      expect(s3?.keys, ['control', 'f']);

      final s4 = matchInstantCommand('find on this page', isMac: false, app: 'notepad.exe');
      expect(s4, isNull);

      final s5 = matchInstantCommand('a little more', lastScroll: (10.0, 0, 240), now: 12.0, isMac: false);
      expect(s5?.kind, 'repeat');
      expect(s5?.scale, 0.5);
    });

    test('blocks unsafe URL schemes in open', () {
      expect(linkError('javascript:alert(1)'), openSchemeRefused);
      expect(linkError('https://example.com/docs'), isNull);
    });
  });

  group('Multilingual Risk Decider & Safety Gate', () {
    test('detects homoglyphs, fullwidth, and multilingual risky stems', () {
      expect(isRiskyText('Ѕеnd Email'), isTrue); // Cyrillic S, e
      expect(isRiskyText('Ｐａｓｓｗｏｒｄ'), isTrue);
      expect(isRiskyText('Eliminar archivo'), isTrue);
      expect(isSafeBackOutButton('Cancel'), isTrue);
      expect(isSafeBackOutButton('Cancelar'), isTrue);
    });

    test('SafetyGate blocks Guide mutating commands and destructive shell commands', () {
      final gate = SafetyGate(confirmations: true);
      final clickCmd = parseLine('click 100 100', width: 1280, height: 720) as SkydiveCommand;
      expect(gate.check(clickCmd, mode: SkydiveMode.guide).verdict, SafetyVerdict.deny);
      expect(gate.check(clickCmd, mode: SkydiveMode.drive).verdict, SafetyVerdict.allow);

      final evilType = parseLine('type "cmd /c ^del C:\\\\important"', width: 1280, height: 720) as SkydiveCommand;
      expect(gate.check(evilType, mode: SkydiveMode.drive).verdict, SafetyVerdict.deny);

      final closeCmd = parseLine('press alt+f4', width: 1280, height: 720) as SkydiveCommand;
      expect(gate.check(closeCmd, mode: SkydiveMode.drive, isWindows: true).verdict, SafetyVerdict.confirm);
    });
  });

  group('StreamGuard, Redact, PNG & Win32', () {
    test('StreamGuard deduplicates and rejects diverging retries', () {
      final guard = StreamGuard();
      expect(guard.feed(const StreamDelta('click ', offset: 0)), 'click ');
      expect(guard.feed(const StreamDelta('click ', offset: 0)), '');
      expect(guard.feed(const StreamDelta('10 20\n', offset: 6)), '10 20\n');
      expect(guard.repeats, 1);

      guard.feed(const StreamDelta('move 1 2\n', offset: 0, attempt: 1));
      expect(guard.diverged, isNotNull);
    });

    test('redact scrubs API keys, Bearer tokens, and URL passwords', () {
      final cleaned = redact('Authorization: Bearer secret_token_12345 sk-abc123456789 https://user:pass1234@proxy:8080');
      expect(cleaned, isNot(contains('secret_token_12345')));
      expect(cleaned, isNot(contains('sk-abc123456789')));
      expect(cleaned, isNot(contains('pass1234')));
    });

    test('PNG encoder produces valid PNG signature and ChangeGate detects diffs', () {
      final rgba = Uint8List.fromList(List.filled(4 * 4 * 4, 128));
      final png = encodeRgbaToPng(rgba, 4, 4);
      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);

      final gate = ChangeGate();
      final (k1, c1, _) = gate.check(rgba, 4, 4, 0.0);
      expect(k1 && c1, isTrue);
      final (k2, c2, _) = gate.check(rgba, 4, 4, 0.5);
      expect(k2 || c2, isFalse);
    });

    test('Windows displays & key mappings resolve cleanly', () {
      expect(normalizeKey('ctrl', isWindows: true), 'control');
      expect(normalizeKey('del', isWindows: true), 'forwarddelete');
      if (Platform.isWindows) {
        final displays = Win32Platform.instance.listDisplays();
        expect(displays, isNotEmpty);
        expect(displays.first.widthPt, greaterThan(0));
      }
      expect(LocalModelDiscovery.isOllamaUrl('http://127.0.0.1:11434'), isTrue);
      expect(LocalModelDiscovery.isOllamaUrl('http://127.0.0.1:8080'), isFalse);
    });
  });
}
