import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../services/local_image_generation.dart';

class ImageGenerationScreen extends StatefulWidget {
  const ImageGenerationScreen({super.key});
  @override
  State<ImageGenerationScreen> createState() => _ImageGenerationScreenState();
}

class _ImageGenerationScreenState extends State<ImageGenerationScreen> {
  final _prompt = TextEditingController();
  final _negative = TextEditingController();
  final _url = TextEditingController(text: 'http://127.0.0.1:7860');
  final _service = LocalImageGeneration();
  String? _savedPath;
  bool _busy = false;
  String? _error;

  Future<void> _generate() async {
    if (_prompt.text.trim().isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; _savedPath = null; });
    try {
      final base64Image = await _service.generate(baseUrl: _url.text.trim(), prompt: _prompt.text.trim(), negativePrompt: _negative.text.trim());
      final dir = await getApplicationSupportDirectory();
      final outDir = Directory('${dir.path}${Platform.pathSeparator}HamzaAI${Platform.pathSeparator}generated');
      await outDir.create(recursive: true);
      final file = File('${outDir.path}${Platform.pathSeparator}image_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(base64Decode(base64Image), flush: true);
      if (mounted) setState(() => _savedPath = file.path);
    } catch (e) { if (mounted) setState(() => _error = '$e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  void dispose() { _prompt.dispose(); _negative.dispose(); _url.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Local Image Studio')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Connect a locally installed AUTOMATIC1111 or Forge server with its API enabled. No cloud image service is used.'),
      const SizedBox(height: 12),
      TextField(controller: _url, decoration: const InputDecoration(labelText: 'Local image API URL')),
      TextField(controller: _prompt, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'Image prompt')),
      TextField(controller: _negative, decoration: const InputDecoration(labelText: 'Negative prompt (optional)')),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: _busy ? null : _generate, icon: const Icon(Icons.image), label: const Text('Generate locally')),
      if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
      if (_savedPath != null) ...[const SizedBox(height: 16), Image.file(File(_savedPath!)), SelectableText('Saved: $_savedPath')],
    ]));
}
