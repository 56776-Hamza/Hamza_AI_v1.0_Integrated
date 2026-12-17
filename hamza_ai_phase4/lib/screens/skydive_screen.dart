import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local_database.dart';
import '../services/local_speech_tts.dart';
import '../skydive/overlay_painter.dart';
import '../skydive/planner.dart';
import '../skydive/providers.dart';
import '../skydive/safety_gate.dart';
import '../skydive/types.dart';

class SkydiveScreen extends StatefulWidget {
  const SkydiveScreen({
    super.key,
    this.initialPrompt,
    this.autoRun = false,
  });

  final String? initialPrompt;
  final bool autoRun;

  @override
  State<SkydiveScreen> createState() => _SkydiveScreenState();
}

class _SkydiveScreenState extends State<SkydiveScreen> with SingleTickerProviderStateMixin {
  final _db = LocalDatabase.instance;
  final _promptCtrl = TextEditingController();
  final _recorder = AudioRecorder();
  final _audioPlayer = AudioPlayer();
  late final TabController _tabCtrl;

  late final SafetyGate _safetyGate;
  late final SkydiveSession _session;

  SkydiveMode _mode = SkydiveMode.dryRun;
  String _providerSpec = 'fake:demo';
  String _localBaseUrl = 'http://127.0.0.1:8080';
  String _apiKey = '';
  String _sttLanguage = 'auto';
  String _whisperModel = 'models/ggml-base.bin';
  String _piperModel = 'models/en_US-lessac-medium.onnx';
  bool _confirmations = true;
  bool _fastPath = true;
  bool _speakReplies = false;
  bool _includeMemoryRag = true;

  bool _busy = false;
  bool _recording = false;
  Frame? _frame;
  List<OverlayItem> _overlayItems = const [];
  String? _answerCard;
  final List<SkydiveLogEntry> _logs = [];

  // Pending confirmation banner state
  SkydiveCommand? _pendingCmd;
  SafetyDecision? _pendingDecision;
  Completer<bool>? _confirmCompleter;
  Timer? _confirmTimer;
  int _confirmRemaining = 30;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _safetyGate = SafetyGate(confirmations: _confirmations, fastPath: _fastPath);
    _session = SkydiveSession(db: _db, safetyGate: _safetyGate);
    if (widget.initialPrompt != null && widget.initialPrompt!.isNotEmpty) {
      _promptCtrl.text = widget.initialPrompt!;
    }
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _localBaseUrl = prefs.getString('baseUrl') ?? _localBaseUrl;
      _whisperModel = prefs.getString('whisperModel') ?? _whisperModel;
      _piperModel = prefs.getString('piperModel') ?? _piperModel;
      _providerSpec = prefs.getString('skydiveProvider') ?? _providerSpec;
      _apiKey = prefs.getString('skydiveApiKey') ?? '';
      _sttLanguage = prefs.getString('skydiveSttLang') ?? 'auto';
      _confirmations = prefs.getBool('skydiveConfirmations') ?? true;
      _fastPath = prefs.getBool('skydiveFastPath') ?? true;
      _speakReplies = prefs.getBool('skydiveSpeakReplies') ?? false;
      _includeMemoryRag = prefs.getBool('skydiveMemoryRag') ?? true;
      final savedMode = prefs.getString('skydiveMode');
      if (savedMode != null) {
        _mode = SkydiveMode.values.firstWhere((m) => m.name == savedMode, orElse: () => SkydiveMode.dryRun);
      }
      _safetyGate.confirmations = _confirmations;
      _safetyGate.fastPath = _fastPath;
    });
    _capturePreview();
    if (widget.autoRun && _promptCtrl.text.trim().isNotEmpty) {
      _runRequest();
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('skydiveProvider', _providerSpec);
    await prefs.setString('skydiveApiKey', _apiKey);
    await prefs.setString('skydiveSttLang', _sttLanguage);
    await prefs.setBool('skydiveConfirmations', _confirmations);
    await prefs.setBool('skydiveFastPath', _fastPath);
    await prefs.setBool('skydiveSpeakReplies', _speakReplies);
    await prefs.setBool('skydiveMemoryRag', _includeMemoryRag);
    await prefs.setString('skydiveMode', _mode.name);
  }

  void _capturePreview() {
    try {
      final cap = _session.captureNow(seq: 0);
      if (mounted) {
        setState(() => _frame = cap.frame);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _logs.insert(0, SkydiveLogEntry(kind: 'error', message: 'Capture error: $e')));
      }
    }
  }

  Future<bool> _askConfirm(SkydiveCommand cmd, SafetyDecision decision) async {
    final comp = Completer<bool>();
    _confirmTimer?.cancel();
    if (!mounted) return false;
    setState(() {
      _pendingCmd = cmd;
      _pendingDecision = decision;
      _confirmCompleter = comp;
      _confirmRemaining = 30;
    });
    _confirmTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || comp.isCompleted) {
        t.cancel();
        return;
      }
      if (_confirmRemaining <= 1) {
        t.cancel();
        _resolveConfirm(false);
      } else {
        setState(() => _confirmRemaining--);
      }
    });
    return comp.future;
  }

  void _resolveConfirm(bool approved) {
    _confirmTimer?.cancel();
    final comp = _confirmCompleter;
    if (mounted) {
      setState(() {
        _pendingCmd = null;
        _pendingDecision = null;
        _confirmCompleter = null;
      });
    }
    if (comp != null && !comp.isCompleted) {
      comp.complete(approved);
    }
  }

  Future<void> _speakText(String text) async {
    if (!_speakReplies || text.trim().isEmpty) return;
    try {
      await speakLocally(text: text, piperModel: _piperModel, audioPlayer: _audioPlayer);
    } catch (_) {}
  }

  Future<void> _toggleMic() async {
    if (_recording) {
      final audioPath = await _recorder.stop();
      if (!mounted) return;
      setState(() => _recording = false);
      if (audioPath != null) await _transcribeAndFill(audioPath);
      return;
    }
    try {
      if (!await _recorder.hasPermission()) throw Exception('Microphone permission denied.');
      final dir = await getTemporaryDirectory();
      final audioPath = p.join(dir.path, 'skydive_voice_${DateTime.now().millisecondsSinceEpoch}.wav');
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: audioPath);
      if (mounted) setState(() => _recording = true);
    } catch (e) {
      setState(() => _logs.insert(0, SkydiveLogEntry(kind: 'error', message: 'Mic error: $e')));
    }
  }

  Future<void> _transcribeAndFill(String audioPath) async {
    try {
      final text = await transcribeLocally(
        audioPath: audioPath,
        whisperModel: _whisperModel,
        language: _sttLanguage,
      );
      if (text.isNotEmpty && mounted) {
        setState(() => _promptCtrl.text = text);
        _runRequest();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _logs.insert(0, SkydiveLogEntry(kind: 'error', message: 'Speech recognition error: $e')));
      }
    }
  }

  Future<void> _runRequest() async {
    final req = _promptCtrl.text.trim();
    if (req.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _answerCard = null;
      _overlayItems = const [];
      _logs.insert(0, SkydiveLogEntry(kind: 'info', message: '[${_mode.label} | $_providerSpec] $req'));
    });

    try {
      final provider = createSkydiveProvider(
        spec: _providerSpec,
        mode: _mode,
        localBaseUrl: _localBaseUrl,
        apiKey: _apiKey,
      );
      final res = await _session.run(
        request: req,
        mode: _mode,
        provider: provider,
        onConfirm: _askConfirm,
        onLog: (entry) {
          if (mounted) setState(() => _logs.insert(0, entry));
        },
        onFrame: (frame) {
          if (mounted) setState(() => _frame = frame);
        },
        onOverlayChanged: (items) {
          if (mounted) setState(() => _overlayItems = items);
        },
        onSay: (text) => _speakText(text),
        onAnswer: (md) {
          if (mounted) setState(() => _answerCard = md);
        },
        sttLanguage: _sttLanguage,
        includeMemoriesAndKnowledge: _includeMemoryRag,
      );
      if (mounted) {
        setState(() {
          _logs.insert(0, SkydiveLogEntry(kind: 'done', message: '${res.status}: ${res.summary}'));
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _logs.insert(0, SkydiveLogEntry(kind: 'error', message: '$e')));
      }
    } finally {
      _resolveConfirm(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings() async {
    final specCtrl = TextEditingController(text: _providerSpec);
    final keyCtrl = TextEditingController(text: _apiKey);
    final langCtrl = TextEditingController(text: _sttLanguage);
    var confirm = _confirmations;
    var fast = _fastPath;
    var speak = _speakReplies;
    var memRag = _includeMemoryRag;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Skydive Companion Settings'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Quick provider presets', style: TextStyle(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [
                        'fake:demo',
                        'local:local-model',
                        'ollama:qwen2.5vl:7b',
                        'gemini:gemini-2.5-flash',
                        'openai:gpt-4o-mini',
                        'anthropic:claude-sonnet-4-20250514',
                      ])
                        ActionChip(
                          label: Text(preset, style: const TextStyle(fontSize: 11)),
                          onPressed: () => specCtrl.text = preset,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: specCtrl,
                    decoration: const InputDecoration(labelText: 'Provider spec (vendor:model)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: keyCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'API Key (optional for local / demo)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: langCtrl,
                    decoration: const InputDecoration(labelText: 'Speech language ISO code (auto, en, es, fr, ur, ar...)'),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Ask before risky actions'),
                    value: confirm,
                    onChanged: (v) => refresh(() => confirm = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Safety fast-path for ordinary text fields'),
                    value: fast,
                    onChanged: (v) => refresh(() => fast = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Speak replies aloud (Piper TTS)'),
                    value: speak,
                    onChanged: (v) => refresh(() => speak = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Share Hamza AI memories & RAG docs with Skydive'),
                    value: memRag,
                    onChanged: (v) => refresh(() => memRag = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved == true) {
      setState(() {
        _providerSpec = specCtrl.text.trim().isEmpty ? 'fake:demo' : specCtrl.text.trim();
        _apiKey = keyCtrl.text.trim();
        _sttLanguage = langCtrl.text.trim().isEmpty ? 'auto' : langCtrl.text.trim();
        _confirmations = confirm;
        _fastPath = fast;
        _speakReplies = speak;
        _includeMemoryRag = memRag;
        _safetyGate.confirmations = confirm;
        _safetyGate.fastPath = fast;
      });
      await _saveSettings();
    }
  }

  @override
  void dispose() {
    _confirmTimer?.cancel();
    _promptCtrl.dispose();
    _tabCtrl.dispose();
    _recorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.flight_takeoff, color: Color(0xFF00D4FF)),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Hamza AI × Skydive',
                style: TextStyle(fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SegmentedButton<SkydiveMode>(
              segments: const [
                ButtonSegment(value: SkydiveMode.dryRun, label: Text('Dry-run')),
                ButtonSegment(value: SkydiveMode.guide, label: Text('Guide')),
                ButtonSegment(value: SkydiveMode.drive, label: Text('Drive')),
              ],
              selected: {_mode},
              onSelectionChanged: _busy
                  ? null
                  : (sel) {
                      setState(() => _mode = sel.first);
                      _saveSettings();
                    },
            ),
          ),
          IconButton(tooltip: 'Refresh screen capture', onPressed: _capturePreview, icon: const Icon(Icons.screenshot_monitor)),
          IconButton(tooltip: 'Clear screen drawings', onPressed: () => setState(() { _overlayItems = const []; _answerCard = null; }), icon: const Icon(Icons.layers_clear_outlined)),
          IconButton(tooltip: 'Skydive Settings', onPressed: _openSettings, icon: const Icon(Icons.tune)),
        ],
      ),
      body: Row(
        children: [
          // Left: Live Screen + Overlay + Prompt bar
          Expanded(
            flex: 3,
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  color: const Color(0xFF171923),
                  child: Row(
                    children: [
                      Chip(
                        avatar: Icon(
                          _mode == SkydiveMode.drive ? Icons.warning_amber : Icons.shield_outlined,
                          size: 16,
                          color: _mode == SkydiveMode.drive ? Colors.orangeAccent : const Color(0xFF00D4FF),
                        ),
                        label: Text('${_mode.label} • $_providerSpec'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _mode.description,
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_busy)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                          onPressed: () => _session.stop(),
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop (Esc ×2)'),
                        ),
                    ],
                  ),
                ),
                if (_pendingCmd != null && _pendingDecision != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D2218),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.orangeAccent),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.security, color: Colors.orangeAccent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Confirm in ${_confirmRemaining}s: ${_pendingCmd!.raw}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              Text(_pendingDecision!.reason, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                            ],
                          ),
                        ),
                        TextButton(onPressed: () => _resolveConfirm(false), child: const Text('Cancel')),
                        const SizedBox(width: 6),
                        FilledButton(onPressed: () => _resolveConfirm(true), child: const Text('Now')),
                      ],
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Stack(
                      children: [
                        Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A0B10),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: _frame == null
                              ? const Center(child: Text('Click the monitor icon above to capture your Windows screen.'))
                              : Center(
                                  child: AspectRatio(
                                    aspectRatio: _frame!.width / _frame!.height,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(10),
                                          child: Image.memory(_frame!.bytes, fit: BoxFit.contain, gaplessPlayback: true),
                                        ),
                                        CustomPaint(
                                          painter: SkydiveOverlayPainter(
                                            items: _overlayItems,
                                            frameWidth: _frame!.width,
                                            frameHeight: _frame!.height,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                        if (_answerCard != null)
                          Positioned(
                            right: 14,
                            bottom: 14,
                            width: 360,
                            child: Card(
                              color: const Color(0xEE1A1D29),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: const BorderSide(color: Color(0xFF00D4FF)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.assistant, size: 18, color: Color(0xFF00D4FF)),
                                        const SizedBox(width: 6),
                                        const Expanded(child: Text('Guide Answer', style: TextStyle(fontWeight: FontWeight.bold))),
                                        IconButton(
                                          icon: const Icon(Icons.close, size: 18),
                                          onPressed: () => setState(() => _answerCard = null),
                                        ),
                                      ],
                                    ),
                                    SelectableText(_answerCard!, style: const TextStyle(fontSize: 13)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Instant command shortcuts strip
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final quick in const [
                          'scroll down',
                          'scroll up',
                          'open notepad',
                          'new tab',
                          'explain what is on my screen',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(quick, style: const TextStyle(fontSize: 11)),
                              onPressed: _busy
                                  ? null
                                  : () {
                                      _promptCtrl.text = quick;
                                      _runRequest();
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: _recording ? 'Stop voice & run' : 'Push-to-talk (Whisper)',
                        onPressed: _busy ? null : _toggleMic,
                        icon: Icon(_recording ? Icons.stop_circle : Icons.mic),
                        color: _recording ? Colors.redAccent : null,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _promptCtrl,
                          onSubmitted: (_) => _runRequest(),
                          decoration: InputDecoration(
                            hintText: 'Talk or type a Skydive task or instant command ("scroll down", "open notepad")...',
                            filled: true,
                            fillColor: const Color(0xFF20222B),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _busy ? null : _runRequest,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Run'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          // Right: Stream, Tasks, Per-App Notes, Six-Clock Replay
          SizedBox(
            width: 380,
            child: Column(
              children: [
                TabBar(
                  controller: _tabCtrl,
                  isScrollable: true,
                  tabs: const [
                    Tab(text: 'Stream'),
                    Tab(text: 'Tasks'),
                    Tab(text: 'App Notes'),
                    Tab(text: 'Clocks'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildStreamTab(),
                      _buildTasksTab(),
                      _buildAppNotesTab(),
                      _buildClocksTab(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamTab() {
    if (_logs.isEmpty) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(16),
        child: Text('Run a demo, instant command, or vision task to see streaming commands, safety gate checks, and six-clock timings.'),
      ));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: _logs.length,
      itemBuilder: (ctx, i) {
        final e = _logs[i];
        final color = switch (e.kind) {
          'error' || 'rejected' => Colors.redAccent,
          'safety' => Colors.orangeAccent,
          'done' => Colors.greenAccent,
          'say' || 'instant' => const Color(0xFF00D4FF),
          _ => Colors.white70,
        };
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFF181A24), borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('[${e.kind.toUpperCase()}] ${e.message}', style: TextStyle(color: color, fontSize: 12.5, fontFamily: 'monospace')),
                if (e.timing != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(e.timing!.format(), style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontFamily: 'monospace')),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTasksTab() {
    final taskCtrl = TextEditingController();
    return StatefulBuilder(
      builder: (ctx, refresh) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(child: TextField(controller: taskCtrl, decoration: const InputDecoration(hintText: 'Add Skydive task...'))),
                IconButton(
                  icon: const Icon(Icons.add_task),
                  onPressed: () async {
                    if (taskCtrl.text.trim().isEmpty) return;
                    await _db.addSkydiveTask(taskCtrl.text.trim());
                    taskCtrl.clear();
                    refresh(() {});
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _db.getSkydiveTasks(),
              builder: (ctx, snap) {
                final rows = snap.data ?? const [];
                if (rows.isEmpty) return const Center(child: Text('No Skydive tasks yet.'));
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (ctx, i) {
                    final r = rows[i];
                    final id = r['id'] as int;
                    final status = r['status'] as String;
                    return ListTile(
                      dense: true,
                      leading: Chip(label: Text(status, style: const TextStyle(fontSize: 10))),
                      title: Text('#$id ${r['title']}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (status != 'done')
                            IconButton(
                              icon: const Icon(Icons.check, size: 18),
                              onPressed: () async { await _db.completeSkydiveTask(id); refresh(() {}); },
                            ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () async { await _db.deleteSkydiveTask(id); refresh(() {}); },
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppNotesTab() {
    final appCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    return StatefulBuilder(
      builder: (ctx, refresh) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                TextField(controller: appCtrl, decoration: const InputDecoration(labelText: 'App name (e.g. Chrome, Outlook, Notepad)')),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Rule for this app only'))),
                    IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () async {
                        if (appCtrl.text.trim().isEmpty || noteCtrl.text.trim().isEmpty) return;
                        try {
                          await _db.addAppNote(appCtrl.text, noteCtrl.text);
                          noteCtrl.clear();
                          refresh(() {});
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                          }
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _db.getAllAppNotes(),
              builder: (ctx, snap) {
                final rows = snap.data ?? const [];
                if (rows.isEmpty) return const Center(child: Text('No per-app notes yet.'));
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (ctx, i) {
                    final r = rows[i];
                    return ListTile(
                      dense: true,
                      title: Text('${r['app_name']}'),
                      subtitle: Text('${r['content']}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () async { await _db.deleteAppNote(r['id'] as int); refresh(() {}); },
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClocksTab() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _db.getSkydiveRuns(),
      builder: (ctx, snap) {
        final runs = snap.data ?? const [];
        if (runs.isEmpty) return const Center(child: Text('No Skydive runs recorded yet.'));
        return ListView.builder(
          itemCount: runs.length,
          itemBuilder: (ctx, i) {
            final r = runs[i];
            final timings = (jsonDecode(r['timings_json'] as String) as List<dynamic>);
            return ExpansionTile(
              title: Text('${r['request']}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${r['mode']} • ${r['provider']} • ${r['status']}'),
              children: [
                for (final t in timings)
                  ListTile(
                    dense: true,
                    title: Text('${(t as Map)['command']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    subtitle: Text('${t['clocks']}', style: const TextStyle(fontSize: 11, color: Colors.white60)),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
