/// Scrub credentials and API tokens from text before display or logging.
const String redactMark = '[redacted]';
const int _minSecretLen = 8;
const int _maxScan = 64 * 1024;
const int _longPiece = 16;
const int _base64Min = 20;

const _authSchemes =
    r'(?:Token|ApiKey|API-Key|OAuth|Digest|Negotiate|Hawk|Mutual|HOBA|MAC|HMAC|AWS4-HMAC-SHA256|SCRAM-SHA-[0-9]+)';

final List<(RegExp, String Function(Match))> _patterns = [
  (
    RegExp(r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=\-]{6,}', caseSensitive: false),
    (m) => '${m.group(1)} $redactMark',
  ),
  (
    RegExp(
      '((?:authorization"?\\s*[:=]\\s*"?)$_authSchemes\\s+)[^\\s"\',;&}]{6,}',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}$redactMark',
  ),
  (
    RegExp(
      r'([?&;](?:key|api[_-]?key|apikey|access[_-]?token|token|secret|sig|signature|x-amz-signature|x-amz-security-token|x-amz-credential|x-goog-signature|x-goog-credential)=)[^&\s"\x27<>]+',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}$redactMark',
  ),
  (
    RegExp(
      r'((?:x-goog-api-key|x-api-key|api[_-]?key|access[_-]?token|authorization)"?\s*[:=]\s*"?)(?!Bearer\b|Basic\b)[^\s"\x27,;&}]{6,}',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}$redactMark',
  ),
  (
    RegExp(
      r'(\b(?:signature|accountkey|sharedaccesskey|sharedaccesssignature)"?\s*=\s*"?)[^\s"\x27,;&}]{6,}',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}$redactMark',
  ),
  (RegExp(r'\bsk-[A-Za-z0-9_\-]{8,}'), (_) => redactMark),
  (RegExp(r'\bxox[abposr]-[A-Za-z0-9\-]{8,}'), (_) => redactMark),
  (RegExp(r'\bvck_[A-Za-z0-9_\-]{16,}'), (_) => redactMark),
  (RegExp(r'\bAIza[0-9A-Za-z_\-]{30,}'), (_) => redactMark),
  (RegExp(r'\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}'), (_) => redactMark),
];

final _tokenRe = RegExp(r'\S+');
final _keyishRun = RegExp(r'(?<![A-Za-z0-9_\-*+/=])[A-Za-z0-9_\-*+/=]{12,}(?![A-Za-z0-9_\-*+/=])');
final _supportId = RegExp(r'^(?:req_|gen-)[A-Za-z0-9]', caseSensitive: false);
final _idLabel = RegExp(
  r'\b(?:request[\s_-]?id|cf[\s_-]?ray|trace[\s_-]?id|trace|correlation[\s_-]?id)["\x27]?\s*(?:[:=]|is)?\s*["\x27`(]?\s*$',
  caseSensitive: false,
);
final _urlRe = RegExp(r'\b[A-Za-z][A-Za-z0-9+.\-]*://[^\s\x27"<>]+');

String _scrubUrlCredentials(Match m) {
  final token = m.group(0)!;
  final start = token.indexOf('://');
  if (start < 0) return token;
  final at = token.lastIndexOf('@');
  if (at < start + 3) return token;
  return '${token.substring(0, start)}://$redactMark${token.substring(at)}';
}

/// Scrubs explicit keys (`extra`), URL credentials, and known token shapes.
String redact(String text, {List<String> extra = const []}) {
  if (text.isEmpty) return text;
  var out = text.length > _maxScan ? text.substring(0, _maxScan) : text;
  final secrets = extra.where((v) => v.length >= _minSecretLen).toSet().toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final s in secrets) {
    if (out.contains(s)) {
      out = out.replaceAll(s, redactMark);
    }
  }
  if (out.contains('://')) {
    out = out.replaceAllMapped(_tokenRe, _scrubUrlCredentials);
  }
  for (final (pat, repl) in _patterns) {
    out = out.replaceAllMapped(pat, repl);
  }
  return out;
}

bool _looksRandom(String piece) {
  if (piece.length < _longPiece) return false;
  var digits = 0;
  var letters = 0;
  final distinct = <int>{};
  for (final code in piece.codeUnits) {
    distinct.add(code);
    if (code >= 48 && code <= 57) {
      digits++;
    } else if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122)) {
      letters++;
    }
  }
  return digits >= 2 && letters >= 2 && distinct.length >= 10;
}

bool _looksBase64(String run) {
  final compact = run.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (compact.length < _base64Min || !_looksRandom(compact)) return false;
  var switches = 0;
  int kind(int c) => (c >= 48 && c <= 57) ? 0 : (c >= 65 && c <= 90 ? 1 : 2);
  for (var i = 1; i < compact.length; i++) {
    if (kind(compact.codeUnitAt(i)) != kind(compact.codeUnitAt(i - 1))) {
      switches++;
    }
  }
  return switches >= 0.3 * compact.length;
}

/// Scrubs unknown random-looking key-like tokens while keeping support IDs.
String scrubLongTokens(String text) {
  if (text.isEmpty) return text;
  final clipped = text.length > _maxScan ? text.substring(0, _maxScan) : text;
  return clipped.replaceAllMapped(_keyishRun, (m) {
    final run = m.group(0)!;
    if (_supportId.hasMatch(run)) return run;
    final start = m.start > 40 ? m.start - 40 : 0;
    if (_idLabel.hasMatch(clipped.substring(start, m.start))) return run;
    if (run.contains('****') && RegExp(r'[A-Za-z0-9]').hasMatch(run)) {
      return redactMark;
    }
    if (run.split(RegExp(r'[-_*+/=]')).any(_looksRandom)) {
      return redactMark;
    }
    if ((run.contains('+') || run.contains('/') || run.contains('=')) && _looksBase64(run)) {
      return redactMark;
    }
    return run;
  });
}

/// Applies [redact] and [scrubLongTokens] for provider error strings.
String redactProviderText(String text, {List<String> extra = const []}) =>
    scrubLongTokens(redact(text, extra: extra));

/// Produces a single safe summary line for an exception.
String errorText(Object exc, {int limit = 300, List<String> extra = const []}) {
  var text = exc.toString().trim();
  if (text.startsWith('Exception: ')) {
    text = text.substring('Exception: '.length);
  }
  text = redact(text, extra: extra).replaceAllMapped(_urlRe, (m) {
    final raw = m.group(0)!;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return '[url]';
    final hasRest = uri.path.replaceAll('/', '').isNotEmpty || uri.hasQuery || uri.hasFragment;
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port${hasRest ? '/…' : ''}';
  });
  text = text.split(RegExp(r'\s+')).join(' ').trim();
  return text.length > limit ? text.substring(0, limit) : text;
}
