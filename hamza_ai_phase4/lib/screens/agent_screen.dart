import 'package:flutter/material.dart';
import '../services/local_agent.dart';
import 'skydive_screen.dart';

class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key});
  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  final _agent = LocalAgent();
  final _path = TextEditingController(text: 'notes/hello.txt');
  final _content = TextEditingController();
  String _result = 'The local agent workspace is isolated from your other files.';
  bool _busy = false;

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try { final result = await action(); if (mounted) setState(() => _result = result); }
    catch (e) { if (mounted) setState(() => _result = 'Error: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  void dispose() { _path.dispose(); _content.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hamza AI Agent')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text(
        'Safe local workspace: the agent can list, read and write files only inside its own workspace. For screen vision, Guide overlays, and gated Windows UI control, launch Skydive Screen Studio below.'))),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SkydiveScreen())),
        icon: const Icon(Icons.flight_takeoff),
        label: const Text('Open Skydive Screen Companion'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _path, decoration: const InputDecoration(labelText: 'Workspace-relative file path')),
      const SizedBox(height: 8),
      TextField(controller: _content, minLines: 4, maxLines: 10, decoration: const InputDecoration(labelText: 'Text to save', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: _busy ? null : () => _run(() => _agent.writeText(_path.text, _content.text)), icon: const Icon(Icons.save), label: const Text('Save file')),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(() => _agent.readText(_path.text)), icon: const Icon(Icons.description), label: const Text('Read file')),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(() async => (await _agent.listFiles()).join('\n').ifEmpty('Workspace is empty.')), icon: const Icon(Icons.folder_open), label: const Text('List files')),
      ]),
      const SizedBox(height: 12),
      const Text('Read-only environment checks'),
      Wrap(spacing: 8, children: [
        TextButton(onPressed: _busy ? null : () => _run(() => _agent.runReadOnlyCheck('python-version')), child: const Text('Python version')),
        TextButton(onPressed: _busy ? null : () => _run(() => _agent.runReadOnlyCheck('git-version')), child: const Text('Git version')),
        TextButton(onPressed: _busy ? null : () => _run(() => _agent.runReadOnlyCheck('flutter-version')), child: const Text('Flutter version')),
      ]),
      if (_busy) const LinearProgressIndicator(),
      const SizedBox(height: 8),
      SelectableText(_result, style: const TextStyle(fontFamily: 'monospace')),
    ]),
  );
}

extension on String { String ifEmpty(String fallback) => isEmpty ? fallback : this; }
