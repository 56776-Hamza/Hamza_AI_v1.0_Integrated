import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A deliberately constrained local workspace. The model never gets direct shell access.
class LocalAgent {
  Future<Directory> workspace() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'HamzaAI', 'workspace'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<List<String>> listFiles() async {
    final dir = await workspace();
    final out = <String>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) out.add(p.relative(entity.path, from: dir.path));
    }
    out.sort();
    return out;
  }

  Future<String> readText(String relativePath) async {
    final file = await _safeFile(relativePath);
    if (!await file.exists()) throw Exception('File does not exist in the Hamza AI workspace.');
    if (await file.length() > 1024 * 1024) throw Exception('Files larger than 1 MB are not read by this tool.');
    return file.readAsString();
  }

  Future<String> writeText(String relativePath, String content) async {
    final file = await _safeFile(relativePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
    return p.relative(file.path, from: (await workspace()).path);
  }

  Future<File> _safeFile(String relativePath) async {
    final dir = await workspace();
    if (relativePath.trim().isEmpty || p.isAbsolute(relativePath)) {
      throw ArgumentError('Use a non-empty relative path inside the workspace.');
    }
    final normalized = p.normalize(relativePath);
    if (normalized == '..' || normalized.startsWith('..${p.separator}')) {
      throw ArgumentError('Path traversal outside the workspace is blocked.');
    }
    final file = File(p.join(dir.path, normalized));
    final resolvedParent = p.normalize(file.absolute.parent.path);
    if (!p.isWithin(dir.absolute.path, resolvedParent) && resolvedParent != dir.absolute.path) {
      throw ArgumentError('Path is outside the workspace.');
    }
    return file;
  }

  /// Only a small read-only allowlist is supported. No arbitrary shell strings.
  Future<String> runReadOnlyCheck(String tool) async {
    final commands = <String, List<dynamic>>{
      'python-version': ['python', ['--version']],
      'git-version': ['git', ['--version']],
      'flutter-version': ['flutter', ['--version']],
    };
    final entry = commands[tool];
    if (entry == null) throw ArgumentError('Tool is not in the read-only allowlist.');
    final result = await Process.run(entry[0] as String, entry[1] as List<String>, runInShell: false);
    return '${result.stdout}'.trim().isNotEmpty ? '${result.stdout}'.trim() : '${result.stderr}'.trim();
  }
}
