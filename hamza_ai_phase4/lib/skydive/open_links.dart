/// URL and app-name resolution rules for `open` commands.
const String openSchemeRefused = 'open_scheme_refused: use an HTTP or HTTPS link or a mailto draft';
const String openInvalidUrl = 'open_invalid_url: check the address and encode spaces as %20';

final RegExp _schemeRe = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:');
final RegExp _domainRe = RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$', caseSensitive: false);
final RegExp _badUrlChars = RegExp(r'[\s\\"<>]|%(?![0-9a-fA-F]{2})');
final RegExp _mailtoUserHost = RegExp(r'^[^@/:,;?&%]+@[\w.-]+$');

/// Common IANA root-zone TLDs used for inferring https:// on bare domains.
const Set<String> commonTlds = {
  'com', 'org', 'net', 'edu', 'gov', 'mil', 'int', 'io', 'ai', 'dev', 'app',
  'co', 'me', 'us', 'uk', 'ca', 'de', 'fr', 'es', 'it', 'nl', 'se', 'no',
  'fi', 'dk', 'ch', 'at', 'be', 'pt', 'pl', 'ru', 'ua', 'tr', 'in', 'jp',
  'kr', 'cn', 'tw', 'hk', 'sg', 'au', 'nz', 'br', 'mx', 'ar', 'cl', 'za',
  'ae', 'sa', 'pk', 'info', 'biz', 'xyz', 'online', 'site', 'store', 'tech',
  'cloud', 'news', 'blog', 'shop', 'live', 'tv', 'fm', 'cc', 'gg', 'sh',
  'to', 'ly', 'so', 'is', 'eu', 'asia', 'pro', 'name', 'wiki', 'page',
  'docs', 'google', 'youtube', 'amazon', 'apple', 'microsoft', 'github',
};

/// Recognizes explicit URLs or bare domains with a real TLD without turning
/// local filenames (`budget.csv`, `Notes.app`, `com.example.app`) into URLs.
String? instantLink(String name) {
  final host = name.split(RegExp(r'[/#?]')).first;
  final colonIdx = host.indexOf(':');
  final domain = colonIdx >= 0 ? host.substring(0, colonIdx) : host;
  final port = colonIdx >= 0 ? host.substring(colonIdx + 1) : '';
  final lowerDomain = domain.toLowerCase();

  var local = (lowerDomain.startsWith('com.') ||
          lowerDomain.startsWith('org.') ||
          lowerDomain.startsWith('net.') ||
          lowerDomain.startsWith('io.')) &&
      '.'.allMatches(domain).length >= 2;
  local |= const ['.app', '.exe', '.txt', '.md', '.pdf', '.docx', '.xlsx', '.csv']
      .any(lowerDomain.endsWith);

  final dotIdx = domain.lastIndexOf('.');
  final tld = dotIdx >= 0 ? domain.substring(dotIdx + 1).toLowerCase() : '';
  final hasValidPort = port.isEmpty || RegExp(r'^\d+$').hasMatch(port);
  if (!local && commonTlds.contains(tld) && _domainRe.hasMatch(domain) && hasValidPort) {
    return 'https://$name';
  }
  if (_schemeRe.hasMatch(name)) {
    return name;
  }
  return null;
}

/// Returns an error string if [name] has a disallowed or malformed URL scheme,
/// or `null` if it is a valid http/https/mailto URL or a plain app/folder name.
String? linkError(String name) {
  final trimmed = name.trim();
  if (!_schemeRe.hasMatch(trimmed)) return null;
  final scheme = trimmed.substring(0, trimmed.indexOf(':')).toLowerCase();
  if (scheme != 'http' && scheme != 'https' && scheme != 'mailto') {
    return openSchemeRefused;
  }
  if (_badUrlChars.hasMatch(trimmed)) return openInvalidUrl;
  try {
    final decoded = Uri.decodeFull(trimmed);
    if (decoded.runes.any((r) => r < 32 || r == 127)) return openInvalidUrl;
    final uri = Uri.parse(trimmed);
    if (scheme == 'mailto') {
      if (trimmed.substring(7).startsWith('//') ||
          trimmed.contains('#') ||
          !_mailtoUserHost.hasMatch(uri.path)) {
        return openInvalidUrl;
      }
      if (uri.hasQuery) {
        for (final field in uri.query.split('&')) {
          final eq = field.indexOf('=');
          if (eq <= 0) return openInvalidUrl;
          final k = field.substring(0, eq).toLowerCase();
          if (k != 'subject' && k != 'body') return openInvalidUrl;
        }
      }
      return null;
    }
    final authority = uri.authority;
    if (uri.host.isEmpty ||
        authority.contains('@') ||
        authority.contains('%') ||
        uri.port == 0 ||
        authority.endsWith(':')) {
      return openInvalidUrl;
    }
  } catch (_) {
    return openInvalidUrl;
  }
  return null;
}
