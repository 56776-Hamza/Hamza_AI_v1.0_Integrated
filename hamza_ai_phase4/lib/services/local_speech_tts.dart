import 'dart:convert';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Checks whether [executable] resolves on `PATH` (or as a file path).
Future<bool> _hasExecutable(String executable) async {
  if (await File(executable).exists()) return true;
  final locator = Platform.isWindows ? 'where.exe' : 'which';
  try {
    final res = await Process.run(locator, [executable], runInShell: false);
    return res.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Synthesizes [text] to a WAV file using `piper` when available, or built-in
/// Windows `System.Speech.Synthesis.SpeechSynthesizer` as an offline fallback.
Future<void> speakLocally({
  required String text,
  required String piperModel,
  required AudioPlayer audioPlayer,
}) async {
  final clean = text.trim();
  if (clean.isEmpty) return;

  final dir = await getTemporaryDirectory();
  final ts = DateTime.now().millisecondsSinceEpoch;
  final output = p.join(dir.path, 'hamza_tts_$ts.wav');
  final executable = Platform.isWindows ? 'piper.exe' : 'piper';

  if (await _hasExecutable(executable) && await File(piperModel).exists()) {
    final proc = await Process.start(executable, ['--model', piperModel, '--output_file', output]);
    proc.stdin.encoding = utf8;
    proc.stdin.write(clean);
    await proc.stdin.close();
    final code = await proc.exitCode;
    if (code != 0) {
      final err = await utf8.decodeStream(proc.stderr);
      throw Exception(err.isEmpty ? 'piper exited with code $code' : err);
    }
    await audioPlayer.setFilePath(output);
    await audioPlayer.play();
    return;
  }

  if (!Platform.isWindows) {
    throw Exception('Install Piper and configure its .onnx voice model path in Settings.');
  }

  final inputTxt = File(p.join(dir.path, 'hamza_tts_in_$ts.txt'));
  await inputTxt.writeAsString(clean, encoding: utf8, flush: true);
  try {
    final res = await Process.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'Add-Type -AssemblyName System.Speech; '
            r'$t = [System.IO.File]::ReadAllText($env:HAMZA_TTS_IN, [System.Text.Encoding]::UTF8); '
            r'$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; '
            r'$s.SetOutputToWaveFile($env:HAMZA_TTS_OUT); '
            r'$s.Speak($t); '
            r'$s.Dispose()',
      ],
      environment: {'HAMZA_TTS_IN': inputTxt.path, 'HAMZA_TTS_OUT': output},
      runInShell: false,
    );
    if (res.exitCode != 0 || !await File(output).exists()) {
      throw Exception('Windows speech synthesis failed: ${res.stderr}'.trim());
    }
    await audioPlayer.setFilePath(output);
    await audioPlayer.play();
  } finally {
    if (await inputTxt.exists()) {
      await inputTxt.delete();
    }
  }
}

/// Transcribes a recorded WAV file using `whisper-cli` when available, or
/// built-in offline Windows `SpeechRecognitionEngine` as a fallback.
Future<String> transcribeLocally({
  required String audioPath,
  required String whisperModel,
  String? language,
}) async {
  final executable = Platform.isWindows ? 'whisper-cli.exe' : 'whisper-cli';
  if (await _hasExecutable(executable) && await File(whisperModel).exists()) {
    final outputPrefix = p.join(p.dirname(audioPath), 'hamza_transcript');
    final args = ['-m', whisperModel, '-f', audioPath, '-otxt', '-of', outputPrefix];
    if (language != null && language.trim().isNotEmpty && language.trim().toLowerCase() != 'auto') {
      args.addAll(['-l', language.trim()]);
    }
    final result = await Process.run(executable, args, runInShell: false);
    if (result.exitCode != 0) throw Exception('${result.stderr}');
    final transcriptFile = File('$outputPrefix.txt');
    if (!await transcriptFile.exists()) throw Exception('Whisper did not create a transcript.');
    final transcript = (await transcriptFile.readAsString()).trim();
    if (transcript.isEmpty) throw Exception('No speech was detected.');
    return transcript;
  }

  if (!Platform.isWindows) {
    throw Exception('Install whisper.cpp, add whisper-cli to PATH, and check the model path.');
  }

  final res = await Process.run(
    'powershell',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'Add-Type -AssemblyName System.Speech; '
          r'$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine; '
          r'$rec.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar)); '
          r'$rec.SetInputToWaveFile($env:HAMZA_WAV_PATH); '
          r'$out = New-Object System.Collections.Generic.List[string]; '
          r'try { while ($true) { $r = $rec.Recognize(); if ($null -eq $r) { break }; if ($r.Text) { $out.Add($r.Text) } } } catch {}; '
          r'$rec.Dispose(); '
          r'[Console]::Out.Write(($out -join " "))',
    ],
    environment: {'HAMZA_WAV_PATH': audioPath},
    runInShell: false,
  );
  if (res.exitCode != 0) {
    throw Exception('Windows speech recognition failed: ${res.stderr}'.trim());
  }
  final transcript = '${res.stdout}'.trim();
  if (transcript.isEmpty) {
    throw Exception('No speech was detected (speak clearly closer to the mic, or install whisper-cli for higher accuracy).');
  }
  return transcript;
}
