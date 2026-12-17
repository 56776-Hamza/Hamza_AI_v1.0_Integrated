import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'keys.dart';
import 'types.dart';

/// Pure-Dart image downscaling, cropping, PNG encoding, change-gating, and event planning.
const int thumbWidth = 96;
const int thumbHeight = 60;
const int scrollPxPerLine = 40;
const int typeChunkSize = 20;

(int, int) fitSize(int width, int height, int maxEdge) {
  final longEdge = math.max(width, height);
  if (longEdge <= maxEdge) return (width, height);
  final s = maxEdge / longEdge;
  return (math.max(1, (width * s).round()), math.max(1, (height * s).round()));
}

/// Bilinear downscale of an RGBA byte buffer.
(Uint8List bytes, int width, int height) downscaleRgba(
  Uint8List src,
  int srcW,
  int srcH,
  int maxEdge,
) {
  final (dstW, dstH) = fitSize(srcW, srcH, maxEdge);
  if (dstW == srcW && dstH == srcH) return (src, srcW, srcH);

  final dst = Uint8List(dstW * dstH * 4);
  final xRatio = srcW / dstW;
  final yRatio = srcH / dstH;

  for (var dy = 0; dy < dstH; dy++) {
    final sy = (dy + 0.5) * yRatio - 0.5;
    final y0 = sy.floor().clamp(0, srcH - 1);
    final y1 = (y0 + 1).clamp(0, srcH - 1);
    final fy = (sy - y0).clamp(0.0, 1.0);
    final row0 = y0 * srcW * 4;
    final row1 = y1 * srcW * 4;

    for (var dx = 0; dx < dstW; dx++) {
      final sx = (dx + 0.5) * xRatio - 0.5;
      final x0 = sx.floor().clamp(0, srcW - 1);
      final x1 = (x0 + 1).clamp(0, srcW - 1);
      final fx = (sx - x0).clamp(0.0, 1.0);

      final i00 = row0 + x0 * 4;
      final i10 = row0 + x1 * 4;
      final i01 = row1 + x0 * 4;
      final i11 = row1 + x1 * 4;
      final outIdx = (dy * dstW + dx) * 4;

      for (var c = 0; c < 3; c++) {
        final top = src[i00 + c] * (1.0 - fx) + src[i10 + c] * fx;
        final bot = src[i01 + c] * (1.0 - fx) + src[i11 + c] * fx;
        dst[outIdx + c] = (top * (1.0 - fy) + bot * fy).round().clamp(0, 255);
      }
      dst[outIdx + 3] = 255;
    }
  }
  return (dst, dstW, dstH);
}

/// Crops an RGBA image to `[x, y, w, h]` clamped to bounds.
(Uint8List bytes, int width, int height) cropRgba(
  Uint8List src,
  int srcW,
  int srcH,
  int x,
  int y,
  int w,
  int h,
) {
  final x0 = x.clamp(0, srcW - 1);
  final y0 = y.clamp(0, srcH - 1);
  final cw = w.clamp(1, srcW - x0);
  final ch = h.clamp(1, srcH - y0);
  final dst = Uint8List(cw * ch * 4);
  for (var row = 0; row < ch; row++) {
    final srcOff = ((y0 + row) * srcW + x0) * 4;
    final dstOff = row * cw * 4;
    dst.setRange(dstOff, dstOff + cw * 4, src, srcOff);
  }
  return (dst, cw, ch);
}

final List<int> _crcTable = () {
  final table = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table[n] = c;
  }
  return table;
}();

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xff] ^ (crc >>> 8);
  }
  return crc ^ 0xffffffff;
}

void _writeUint32BE(BytesBuilder out, int v) {
  out.addByte((v >>> 24) & 0xff);
  out.addByte((v >>> 16) & 0xff);
  out.addByte((v >>> 8) & 0xff);
  out.addByte(v & 0xff);
}

void _writePngChunk(BytesBuilder out, String type, List<int> data) {
  _writeUint32BE(out, data.length);
  final typeAndData = <int>[...type.codeUnits, ...data];
  out.add(typeAndData);
  _writeUint32BE(out, _crc32(typeAndData));
}

/// Encodes an RGBA8888 buffer into a valid PNG (RGB 8-bit) without external dependencies.
Uint8List encodeRgbaToPng(Uint8List rgba, int width, int height) {
  final scanlines = Uint8List(height * (1 + width * 3));
  for (var y = 0; y < height; y++) {
    final dstRow = y * (1 + width * 3);
    scanlines[dstRow] = 0; // filter type 0 (None)
    final srcRow = y * width * 4;
    for (var x = 0; x < width; x++) {
      final s = srcRow + x * 4;
      final d = dstRow + 1 + x * 3;
      scanlines[d] = rgba[s];
      scanlines[d + 1] = rgba[s + 1];
      scanlines[d + 2] = rgba[s + 2];
    }
  }
  final compressed = ZLibCodec(level: 3).encode(scanlines);

  final ihdr = BytesBuilder();
  _writeUint32BE(ihdr, width);
  _writeUint32BE(ihdr, height);
  ihdr.addByte(8); // bit depth
  ihdr.addByte(2); // color type: RGB
  ihdr.addByte(0); // compression
  ihdr.addByte(0); // filter
  ihdr.addByte(0); // interlace

  final png = BytesBuilder();
  png.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  _writePngChunk(png, 'IHDR', ihdr.takeBytes());
  _writePngChunk(png, 'IDAT', compressed);
  _writePngChunk(png, 'IEND', const []);
  return png.takeBytes();
}

/// Computes a 96x60 grayscale thumbnail from RGBA pixels.
Uint8List grayscaleThumbnail(Uint8List rgba, int width, int height) {
  final thumb = Uint8List(thumbWidth * thumbHeight);
  for (var ty = 0; ty < thumbHeight; ty++) {
    final sy = ((ty + 0.5) * height / thumbHeight).floor().clamp(0, height - 1);
    for (var tx = 0; tx < thumbWidth; tx++) {
      final sx = ((tx + 0.5) * width / thumbWidth).floor().clamp(0, width - 1);
      final idx = (sy * width + sx) * 4;
      final lum = ((rgba[idx] * 299 + rgba[idx + 1] * 587 + rgba[idx + 2] * 114) ~/ 1000);
      thumb[ty * thumbWidth + tx] = lum;
    }
  }
  return thumb;
}

double thumbnailDiffScore(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return 255.0;
  var sum = 0;
  for (var i = 0; i < b.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / b.length;
}

/// Keeps a frame only when it differs enough from the previous kept frame or heartbeat elapsed.
class ChangeGate {
  ChangeGate({this.threshold = 1.5, this.heartbeatS = 2.0});

  final double threshold;
  final double heartbeatS;
  Uint8List? _lastThumb;
  double? _lastKeptT;

  (bool keep, bool changed, double score) check(Uint8List rgba, int width, int height, double t) {
    final th = grayscaleThumbnail(rgba, width, height);
    final score = thumbnailDiffScore(_lastThumb, th);
    final changed = score >= threshold;
    final heartbeat = _lastKeptT == null || (t - _lastKeptT!) >= heartbeatS;
    final keep = changed || heartbeat;
    if (keep) {
      _lastThumb = th;
      _lastKeptT = t;
    }
    return (keep, changed, score);
  }

  void reset() {
    _lastThumb = null;
    _lastKeptT = null;
  }
}

/// Maps downscaled screenshot pixels <-> global display coordinates.
class FrameMapping {
  const FrameMapping({
    required this.shotW,
    required this.shotH,
    required this.originX,
    required this.originY,
    required this.widthPt,
    required this.heightPt,
    this.displayId = 0,
  });

  factory FrameMapping.forFrame(Frame frame) {
    final d = frame.display ??
        DisplayGeometry(
          displayId: 0,
          x: 0,
          y: 0,
          widthPt: frame.width.toDouble(),
          heightPt: frame.height.toDouble(),
        );
    return FrameMapping(
      shotW: frame.width,
      shotH: frame.height,
      originX: d.x,
      originY: d.y,
      widthPt: d.widthPt,
      heightPt: d.heightPt,
      displayId: d.displayId,
    );
  }

  final int shotW;
  final int shotH;
  final double originX;
  final double originY;
  final double widthPt;
  final double heightPt;
  final int displayId;

  (double gx, double gy) toGlobal(num x, num y) {
    final cx = x.toDouble().clamp(0.0, (shotW - 1).toDouble());
    final cy = y.toDouble().clamp(0.0, (shotH - 1).toDouble());
    final gx = originX + (cx + 0.5) * widthPt / shotW;
    final gy = originY + (cy + 0.5) * heightPt / shotH;
    return (double.parse(gx.toStringAsFixed(1)), double.parse(gy.toStringAsFixed(1)));
  }

  (int sx, int sy)? toShot(double gx, double gy) {
    final lx = gx - originX;
    final ly = gy - originY;
    if (lx < 0 || lx >= widthPt || ly < 0 || ly >= heightPt) return null;
    return ((lx * shotW / widthPt).floor(), (ly * shotH / heightPt).floor());
  }
}

/// Low-level OS input event planned from a [SkydiveCommand].
class OSEvent {
  const OSEvent({
    required this.kind,
    this.x,
    this.y,
    this.button = 'left',
    this.clickState = 1,
    this.keycode,
    this.key,
    this.flags = 0,
    this.text,
    this.dx = 0,
    this.dy = 0,
    this.ms = 0,
  });

  final String kind; // mouse_move | mouse_down | mouse_up | mouse_drag | key_down | key_up | scroll | unicode | sleep
  final double? x;
  final double? y;
  final String button;
  final int clickState;
  final int? keycode;
  final String? key;
  final int flags;
  final String? text;
  final int dx;
  final int dy;
  final int ms;

  String describe() {
    if (kind == 'mouse_move' || kind == 'mouse_down' || kind == 'mouse_up' || kind == 'mouse_drag') {
      final extra = kind != 'mouse_move' ? ' $button' : '';
      final where = (x == null || y == null) ? 'cursor' : '${x!.toStringAsFixed(1)},${y!.toStringAsFixed(1)}';
      return '$kind($where)$extra';
    }
    if (kind == 'key_down' || kind == 'key_up') {
      return '$kind($key)';
    }
    if (kind == 'scroll') {
      return 'scroll(${x?.toStringAsFixed(1)},${y?.toStringAsFixed(1)} dx=$dx dy=$dy)';
    }
    if (kind == 'unicode') {
      final t = text ?? '';
      return 'unicode(${t.length > 40 ? '${t.substring(0, 40)}...' : t})';
    }
    if (kind == 'sleep') return 'sleep(${ms}ms)';
    return kind;
  }
}

class HeldState {
  final List<String> keys = [];
  String? button;

  List<String> get modifiers => keys.where(modifierKeys.contains).toList();
  int get flags => flagsFor(modifiers);

  HeldState copy() {
    final c = HeldState();
    c.keys.addAll(keys);
    c.button = button;
    return c;
  }
}

List<OSEvent> releaseAllEvents(HeldState held) {
  final evs = <OSEvent>[];
  if (held.button != null) {
    evs.add(OSEvent(kind: 'mouse_up', button: held.button!));
    held.button = null;
  }
  while (held.keys.isNotEmpty) {
    final k = held.keys.removeLast();
    evs.add(OSEvent(kind: 'key_up', keycode: keyCodes[k], key: k, flags: held.flags));
  }
  return evs;
}

/// Translates one validated [SkydiveCommand] into [OSEvent]s. Mutates [held].
List<OSEvent> planEvents(SkydiveCommand cmd, FrameMapping? mapping, HeldState held) {
  final a = cmd.args;
  final f = held.flags;
  final v = cmd.verb;

  if ((v == 'move' || v == 'click' || v == 'double' || v == 'scroll' || v == 'drag') &&
      mapping == null) {
    throw StateError('Pointer command without a frame mapping');
  }

  if (v == 'move') {
    final (x, y) = mapping!.toGlobal(a['x'] as num, a['y'] as num);
    if (held.button != null) {
      return [OSEvent(kind: 'mouse_drag', x: x, y: y, button: held.button!, flags: f)];
    }
    return [OSEvent(kind: 'mouse_move', x: x, y: y, flags: f)];
  }

  if (v == 'click' || v == 'double') {
    final (x, y) = mapping!.toGlobal(a['x'] as num, a['y'] as num);
    final button = (a['button'] as String?) ?? 'left';
    final count = v == 'double' ? 2 : (a['count'] as int? ?? 1);
    final evs = <OSEvent>[OSEvent(kind: 'mouse_move', x: x, y: y, flags: f)];
    for (var n = 1; n <= count; n++) {
      evs.add(OSEvent(kind: 'mouse_down', x: x, y: y, button: button, clickState: n, flags: f));
      evs.add(OSEvent(kind: 'mouse_up', x: x, y: y, button: button, clickState: n, flags: f));
    }
    return evs;
  }

  if (v == 'drag') {
    final (x1, y1) = mapping!.toGlobal(a['x1'] as num, a['y1'] as num);
    final (x2, y2) = mapping.toGlobal(a['x2'] as num, a['y2'] as num);
    final evs = <OSEvent>[
      OSEvent(kind: 'mouse_move', x: x1, y: y1, flags: f),
      OSEvent(kind: 'mouse_down', x: x1, y: y1, flags: f),
      const OSEvent(kind: 'sleep', ms: 50),
    ];
    const steps = 8;
    for (var i = 1; i <= steps; i++) {
      evs.add(OSEvent(
        kind: 'mouse_drag',
        x: x1 + (x2 - x1) * i / steps,
        y: y1 + (y2 - y1) * i / steps,
        flags: f,
      ));
      evs.add(const OSEvent(kind: 'sleep', ms: 12));
    }
    evs.add(OSEvent(kind: 'mouse_up', x: x2, y: y2, flags: f));
    return evs;
  }

  if (v == 'scroll') {
    final (x, y) = mapping!.toGlobal(a['x'] as num, a['y'] as num);
    final dy = (a['dy'] as int?) ?? 0;
    final dx = (a['dx'] as int?) ?? 0;
    var linesY = dy != 0 ? -(dy / scrollPxPerLine).round() : 0;
    var linesX = dx != 0 ? -(dx / scrollPxPerLine).round() : 0;
    if (dy != 0 && linesY == 0) linesY = dy > 0 ? -1 : 1;
    if (dx != 0 && linesX == 0) linesX = dx > 0 ? -1 : 1;
    return [
      OSEvent(kind: 'mouse_move', x: x, y: y, flags: f),
      OSEvent(kind: 'scroll', x: x, y: y, dx: linesX, dy: linesY, flags: f),
    ];
  }

  if (v == 'type') {
    final text = (a['text'] as String?) ?? '';
    final evs = <OSEvent>[];
    for (var i = 0; i < text.length; i += typeChunkSize) {
      final end = math.min(i + typeChunkSize, text.length);
      evs.add(OSEvent(kind: 'unicode', text: text.substring(i, end), flags: f));
    }
    return evs;
  }

  if (v == 'press') {
    final keys = ((a['keys'] as List<dynamic>?) ?? []).cast<String>();
    final mods = keys.where(modifierKeys.contains).toList();
    final mains = keys.where((k) => !modifierKeys.contains(k)).toList();
    final flags = f | flagsFor(mods);
    final evs = <OSEvent>[];
    var acc = f;
    for (final m in mods) {
      acc |= flagsFor([m]);
      evs.add(OSEvent(kind: 'key_down', keycode: keyCodes[m], key: m, flags: acc));
    }
    for (final k in mains) {
      evs.add(OSEvent(kind: 'key_down', keycode: keyCodes[k], key: k, flags: flags));
      evs.add(OSEvent(kind: 'key_up', keycode: keyCodes[k], key: k, flags: flags));
    }
    for (final m in mods.reversed) {
      acc = (acc & ~flagsFor([m])) | f;
      evs.add(OSEvent(kind: 'key_up', keycode: keyCodes[m], key: m, flags: acc));
    }
    return evs;
  }

  if (v == 'hold' && a['key'] == 'mouse') {
    if (held.button != null) return const [];
    held.button = (a['button'] as String?) ?? 'left';
    return [OSEvent(kind: 'mouse_down', button: held.button!, flags: f)];
  }

  if (v == 'release' && a['key'] == 'mouse') {
    if (held.button == null) return const [];
    final btn = held.button!;
    held.button = null;
    return [OSEvent(kind: 'mouse_up', button: btn, flags: f)];
  }

  if (v == 'hold') {
    final k = a['key'] as String;
    if (held.keys.contains(k)) return const [];
    held.keys.add(k);
    return [OSEvent(kind: 'key_down', keycode: keyCodes[k], key: k, flags: held.flags)];
  }

  if (v == 'release') {
    final k = a['key'] as String;
    if (k == 'all') return releaseAllEvents(held);
    if (!held.keys.contains(k)) return const [];
    held.keys.remove(k);
    return [OSEvent(kind: 'key_up', keycode: keyCodes[k], key: k, flags: held.flags)];
  }

  if (v == 'wait') {
    return [OSEvent(kind: 'sleep', ms: a['ms'] as int)];
  }

  return const [];
}
