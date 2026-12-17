import 'dart:convert';
import 'package:http/http.dart' as http;

/// Optional adapter for a locally installed AUTOMATIC1111/Forge-compatible API.
/// It sends requests only to the configured local endpoint.
class LocalImageGeneration {
  Future<String> generate({required String baseUrl, required String prompt,
    String negativePrompt = '', int width = 512, int height = 512, int steps = 15}) async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/sdapi/v1/txt2img');
    final response = await http.post(uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'prompt': prompt, 'negative_prompt': negativePrompt,
        'width': width, 'height': height, 'steps': steps, 'batch_size': 1}),
    ).timeout(const Duration(minutes: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Local image server returned HTTP ${response.statusCode}: ${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final images = data['images'] as List<dynamic>?;
    if (images == null || images.isEmpty) throw Exception('Image server returned no images.');
    return images.first as String; // base64 PNG data, without data URL prefix
  }
}
