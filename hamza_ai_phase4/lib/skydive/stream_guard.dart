/// Guards streamed text deltas against duplicate chunks, reordering, or diverging retries.
class StreamDelta {
  const StreamDelta(this.text, {required this.offset, this.attempt = 0});
  final String text;
  final int offset;
  final int attempt;
}

class StreamGuard {
  static const int maxPending = 256;

  String text = '';
  int attempt = 0;
  String _got = '';
  final Map<int, String> _pending = {};
  int repeats = 0;
  int reordered = 0;
  int restarts = 0;
  String? diverged;

  int get missing => _pending.length;

  /// Feeds a raw [String] or positioned [StreamDelta], returning only new contiguous text.
  String feed(Object chunk) {
    if (diverged != null) return '';
    if (chunk is String) {
      _got += chunk;
      return _emit();
    }
    if (chunk is! StreamDelta) {
      throw ArgumentError('Expected String or StreamDelta');
    }
    if (chunk.attempt < attempt) {
      repeats++;
      return '';
    }
    if (chunk.attempt > attempt) {
      attempt = chunk.attempt;
      restarts++;
      _got = '';
      _pending.clear();
    }
    final o = chunk.offset;
    final s = chunk.text;
    if (o < 0) return _stop('a chunk with a negative offset');
    final end = o + s.length;
    final have = _got.length;
    if (end <= have) {
      if (_got.substring(o, end) != s) {
        return _stop('the same part of the reply arrived with different text');
      }
      repeats++;
      return '';
    }
    if (o > have) {
      final existing = _pending[o];
      if (existing != null && existing != s) {
        return _stop('the same part of the reply arrived with different text');
      }
      if (existing != null) {
        repeats++;
        return '';
      }
      if (_pending.length >= maxPending) {
        return _stop('too many chunks out of order');
      }
      _pending[o] = s;
      reordered++;
      return '';
    }
    final overlap = have - o;
    if (_got.substring(o) != s.substring(0, overlap)) {
      return _stop('the same part of the reply arrived with different text');
    }
    _got += s.substring(overlap);
    _drain();
    return _emit();
  }

  void _drain() {
    while (_pending.isNotEmpty) {
      final have = _got.length;
      final ready = _pending.keys.where((o) => o <= have).toList()..sort();
      if (ready.isEmpty) return;
      for (final o in ready) {
        final s = _pending.remove(o)!;
        final curHave = _got.length;
        if (o + s.length <= curHave) {
          if (_got.substring(o, o + s.length) != s) {
            _stop('the same part of the reply arrived with different text');
            return;
          }
          continue;
        }
        final overlap = curHave - o;
        if (_got.substring(o) != s.substring(0, overlap)) {
          _stop('the same part of the reply arrived with different text');
          return;
        }
        _got += s.substring(overlap);
      }
    }
  }

  String _emit() {
    if (diverged != null) return '';
    final n = text.length;
    if (_got.length <= n) {
      if (text.substring(0, _got.length) != _got) {
        return _stop('the model started its reply over with different lines');
      }
      return '';
    }
    if (_got.substring(0, n) != text) {
      return _stop('the model started its reply over with different lines');
    }
    final added = _got.substring(n);
    text = _got;
    return added;
  }

  String _stop(String why) {
    diverged = why;
    _pending.clear();
    return '';
  }
}
