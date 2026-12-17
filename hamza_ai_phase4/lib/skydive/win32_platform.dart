import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'capture_and_png.dart';
import 'keys.dart';
import 'open_links.dart';
import 'types.dart';

/// Pure dart:ffi Windows backend for screen capture, display enumeration,
/// DPI awareness, SendInput mouse/keyboard injection, kill-switch monitoring,
/// and safe app/URL opening.
const int ourInputTag = 0x05C7D1FE;

const int _inputMouse = 0;
const int _inputKeyboard = 1;

const int _mouseMove = 0x0001;
const int _mouseLeftDown = 0x0002;
const int _mouseLeftUp = 0x0004;
const int _mouseRightDown = 0x0008;
const int _mouseRightUp = 0x0010;
const int _mouseMiddleDown = 0x0020;
const int _mouseMiddleUp = 0x0040;
const int _mouseWheel = 0x0800;
const int _mouseHWheel = 0x1000;
const int _mouseVirtualDesk = 0x4000;
const int _mouseAbsolute = 0x8000;

const int _keyExtended = 0x0001;
const int _keyUp = 0x0002;
const int _keyUnicode = 0x0004;
const int _wheelDelta = 120;

const int _smXVirtualScreen = 76;
const int _smYVirtualScreen = 77;
const int _smCxVirtualScreen = 78;
const int _smCyVirtualScreen = 79;
const int _smCxScreen = 0;
const int _smCyScreen = 1;

const int _srcCopy = 0x00CC0020;
const int _captureBlt = 0x40000000;
const int _dibRgbColors = 0;
const int _heapZeroMemory = 0x00000008;
const int _vkEscape = 0x1B;

final class _Point extends Struct {
  @Int32()
  external int x;
  @Int32()
  external int y;
}

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _MonitorInfoExW extends Struct {
  @Uint32()
  external int cbSize;
  external _Rect rcMonitor;
  external _Rect rcWork;
  @Uint32()
  external int dwFlags;
  @Array(32)
  external Array<Uint16> szDevice;
}

final class _MouseInput extends Struct {
  @Int32()
  external int dx;
  @Int32()
  external int dy;
  @Uint32()
  external int mouseData;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @IntPtr()
  external int dwExtraInfo;
}

final class _KeybdInput extends Struct {
  @Uint16()
  external int wVk;
  @Uint16()
  external int wScan;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @IntPtr()
  external int dwExtraInfo;
}

final class _HardwareInput extends Struct {
  @Uint32()
  external int uMsg;
  @Uint16()
  external int wParamL;
  @Uint16()
  external int wParamH;
}

final class _InputUnion extends Union {
  external _MouseInput mi;
  external _KeybdInput ki;
  external _HardwareInput hi;
}

final class _WinInput extends Struct {
  @Uint32()
  external int type;
  external _InputUnion u;
}

final class _BitmapInfoHeader extends Struct {
  @Uint32()
  external int biSize;
  @Int32()
  external int biWidth;
  @Int32()
  external int biHeight;
  @Uint16()
  external int biPlanes;
  @Uint16()
  external int biBitCount;
  @Uint32()
  external int biCompression;
  @Uint32()
  external int biSizeImage;
  @Int32()
  external int biXPelsPerMeter;
  @Int32()
  external int biYPelsPerMeter;
  @Uint32()
  external int biClrUsed;
  @Uint32()
  external int biClrImportant;
}

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int dwTime;
}

typedef _MonitorEnumProcNative = Int32 Function(IntPtr hMonitor, IntPtr hdc, Pointer<_Rect> lprc, IntPtr dwData);

class _Win32Bindings {
  _Win32Bindings()
      : kernel32 = DynamicLibrary.open('kernel32.dll'),
        user32 = DynamicLibrary.open('user32.dll'),
        gdi32 = DynamicLibrary.open('gdi32.dll') {
    heap = _getProcessHeap();
  }

  final DynamicLibrary kernel32;
  final DynamicLibrary user32;
  final DynamicLibrary gdi32;
  late final int heap;

  late final int Function() _getProcessHeap =
      kernel32.lookupFunction<IntPtr Function(), int Function()>('GetProcessHeap');
  late final Pointer<Void> Function(int, int, int) _heapAlloc = kernel32.lookupFunction<
      Pointer<Void> Function(IntPtr, Uint32, IntPtr),
      Pointer<Void> Function(int, int, int)>('HeapAlloc');
  late final int Function(int, int, Pointer<Void>) _heapFree = kernel32.lookupFunction<
      Int32 Function(IntPtr, Uint32, Pointer<Void>),
      int Function(int, int, Pointer<Void>)>('HeapFree');

  Pointer<T> alloc<T extends NativeType>(int byteCount) =>
      _heapAlloc(heap, _heapZeroMemory, byteCount).cast<T>();

  void free(Pointer<NativeType> ptr) {
    if (ptr != nullptr) _heapFree(heap, 0, ptr.cast<Void>());
  }

  late final int Function(int) getSystemMetrics =
      user32.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
  late final int Function(Pointer<_Point>) getCursorPos =
      user32.lookupFunction<Int32 Function(Pointer<_Point>), int Function(Pointer<_Point>)>('GetCursorPos');
  late final int Function(int, Pointer<_WinInput>, int) sendInput = user32.lookupFunction<
      Uint32 Function(Uint32, Pointer<_WinInput>, Int32),
      int Function(int, Pointer<_WinInput>, int)>('SendInput');
  late final int Function(int, int) mapVirtualKeyW =
      user32.lookupFunction<Uint32 Function(Uint32, Uint32), int Function(int, int)>('MapVirtualKeyW');
  late final int Function(int) getAsyncKeyState =
      user32.lookupFunction<Int16 Function(Int32), int Function(int)>('GetAsyncKeyState');
  late final int Function(Pointer<_LastInputInfo>) getLastInputInfo = user32.lookupFunction<
      Int32 Function(Pointer<_LastInputInfo>),
      int Function(Pointer<_LastInputInfo>)>('GetLastInputInfo');
  late final int Function() getForegroundWindow =
      user32.lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
  late final int Function(int, Pointer<Uint16>, int) getWindowTextW = user32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint16>, Int32),
      int Function(int, Pointer<Uint16>, int)>('GetWindowTextW');
  late final int Function(int, Pointer<_MonitorInfoExW>) getMonitorInfoW = user32.lookupFunction<
      Int32 Function(IntPtr, Pointer<_MonitorInfoExW>),
      int Function(int, Pointer<_MonitorInfoExW>)>('GetMonitorInfoW');
  late final int Function(int, Pointer<_Rect>, Pointer<NativeFunction<_MonitorEnumProcNative>>, int)
      enumDisplayMonitors = user32.lookupFunction<
          Int32 Function(
              IntPtr, Pointer<_Rect>, Pointer<NativeFunction<_MonitorEnumProcNative>>, IntPtr),
          int Function(
              int, Pointer<_Rect>, Pointer<NativeFunction<_MonitorEnumProcNative>>, int)>(
          'EnumDisplayMonitors');

  late final int Function(int) getDC =
      user32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GetDC');
  late final int Function(int, int) releaseDC =
      user32.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('ReleaseDC');
  late final int Function(int) createCompatibleDC =
      gdi32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('CreateCompatibleDC');
  late final int Function(int) deleteDC =
      gdi32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');
  late final int Function(int, int, int) createCompatibleBitmap =
      gdi32.lookupFunction<IntPtr Function(IntPtr, Int32, Int32), int Function(int, int, int)>(
          'CreateCompatibleBitmap');
  late final int Function(int, int) selectObject =
      gdi32.lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>('SelectObject');
  late final int Function(int) deleteObject =
      gdi32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');
  late final int Function(int, int, int, int, int, int, int, int, int) bitBlt = gdi32.lookupFunction<
      Int32 Function(IntPtr, Int32, Int32, Int32, Int32, IntPtr, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int, int, int)>('BitBlt');
  late final int Function(int, int, int, int, Pointer<Uint8>, Pointer<_BitmapInfoHeader>, int) getDIBits =
      gdi32.lookupFunction<
          Int32 Function(
              IntPtr, IntPtr, Uint32, Uint32, Pointer<Uint8>, Pointer<_BitmapInfoHeader>, Uint32),
          int Function(
              int, int, int, int, Pointer<Uint8>, Pointer<_BitmapInfoHeader>, int)>('GetDIBits');
}

class Win32Platform {
  Win32Platform._();
  static final Win32Platform instance = Win32Platform._();

  _Win32Bindings? _win;
  bool _dpiAware = false;

  // Static accumulator for synchronous EnumDisplayMonitors callback.
  static final List<DisplayGeometry> _enumFound = [];
  static _Win32Bindings? _enumBindings;

  _Win32Bindings get _api {
    if (!Platform.isWindows) {
      throw UnsupportedError('Win32Platform is only available on Windows');
    }
    return _win ??= _Win32Bindings();
  }

  /// Enables per-monitor DPI awareness (once) so capture and SendInput use physical pixels.
  void ensureDpiAware() {
    if (_dpiAware || !Platform.isWindows) return;
    final api = _api;
    try {
      final setCtx = api.user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'SetProcessDpiAwarenessContext',
      );
      if (setCtx(-4) != 0) {
        _dpiAware = true;
        return;
      }
    } catch (_) {}
    try {
      final shcore = DynamicLibrary.open('shcore.dll');
      final setAware = shcore.lookupFunction<Int32 Function(Int32), int Function(int)>(
        'SetProcessDpiAwareness',
      );
      setAware(2);
    } catch (_) {}
    _dpiAware = true;
  }

  static int _onMonitorEnum(int hMonitor, int hdc, Pointer<_Rect> lprc, int dwData) {
    final api = _enumBindings;
    if (api == null) return 1;
    final info = api.alloc<_MonitorInfoExW>(sizeOf<_MonitorInfoExW>());
    try {
      info.ref.cbSize = sizeOf<_MonitorInfoExW>();
      if (api.getMonitorInfoW(hMonitor, info) != 0) {
        final rect = info.ref.rcMonitor;
        final chars = <int>[];
        for (var i = 0; i < 32; i++) {
          final ch = info.ref.szDevice[i];
          if (ch == 0) break;
          chars.add(ch);
        }
        final dev = String.fromCharCodes(chars);
        final numMatch = RegExp(r'(\d+)$').firstMatch(dev);
        final id = numMatch != null ? int.parse(numMatch.group(1)!) : (_enumFound.length + 1);
        _enumFound.add(DisplayGeometry(
          displayId: id,
          x: rect.left.toDouble(),
          y: rect.top.toDouble(),
          widthPt: (rect.right - rect.left).toDouble(),
          heightPt: (rect.bottom - rect.top).toDouble(),
          scale: 1.0,
          isMain: (info.ref.dwFlags & 1) != 0,
        ));
      }
    } finally {
      api.free(info);
    }
    return 1;
  }

  /// Enumerates physical displays on Windows.
  List<DisplayGeometry> listDisplays() {
    if (!Platform.isWindows) {
      return const [DisplayGeometry(displayId: 1, x: 0, y: 0, widthPt: 1280, heightPt: 720)];
    }
    ensureDpiAware();
    final api = _api;
    _enumFound.clear();
    _enumBindings = api;
    final cb = Pointer.fromFunction<_MonitorEnumProcNative>(_onMonitorEnum, 0);
    api.enumDisplayMonitors(0, nullptr, cb, 0);
    _enumBindings = null;
    if (_enumFound.isEmpty) {
      final w = api.getSystemMetrics(_smCxScreen);
      final h = api.getSystemMetrics(_smCyScreen);
      return [
        DisplayGeometry(
          displayId: 1,
          x: 0,
          y: 0,
          widthPt: (w > 0 ? w : 1280).toDouble(),
          heightPt: (h > 0 ? h : 720).toDouble(),
        ),
      ];
    }
    _enumFound.sort((a, b) {
      if (a.isMain != b.isMain) return a.isMain ? -1 : 1;
      final cx = a.x.compareTo(b.x);
      return cx != 0 ? cx : a.y.compareTo(b.y);
    });
    return List<DisplayGeometry>.from(_enumFound);
  }

  /// Returns the current global cursor position in physical pixels.
  (double x, double y) cursorPosition() {
    if (!Platform.isWindows) return (0, 0);
    ensureDpiAware();
    final api = _api;
    final pt = api.alloc<_Point>(sizeOf<_Point>());
    try {
      if (api.getCursorPos(pt) == 0) return (0, 0);
      return (pt.ref.x.toDouble(), pt.ref.y.toDouble());
    } finally {
      api.free(pt);
    }
  }

  /// Returns the current foreground window title, if available.
  String? foregroundWindowTitle() {
    if (!Platform.isWindows) return null;
    final api = _api;
    final hwnd = api.getForegroundWindow();
    if (hwnd == 0) return null;
    final buf = api.alloc<Uint16>(256 * 2);
    try {
      final len = api.getWindowTextW(hwnd, buf, 256);
      if (len <= 0) return null;
      return String.fromCharCodes(buf.asTypedList(len)).trim();
    } finally {
      api.free(buf);
    }
  }

  /// Captures [display] via Win32 GDI, downscales to [maxEdge], and encodes PNG.
  ({Frame frame, Uint8List rgba}) captureDisplay(
    DisplayGeometry display, {
    int maxEdge = 1280,
    double sessionTime = 0,
    int seq = 0,
    ChangeGate? changeGate,
  }) {
    ensureDpiAware();
    final api = _api;
    final left = display.x.round();
    final top = display.y.round();
    final w = display.widthPt.round();
    final h = display.heightPt.round();
    if (w <= 0 || h <= 0) {
      throw StateError('Invalid display dimensions ${w}x$h');
    }

    final screenDc = api.getDC(0);
    final memDc = api.createCompatibleDC(screenDc);
    final bmp = api.createCompatibleBitmap(screenDc, w, h);
    final oldObj = api.selectObject(memDc, bmp);
    final bmi = api.alloc<_BitmapInfoHeader>(sizeOf<_BitmapInfoHeader>());
    final rawBuf = api.alloc<Uint8>(w * h * 4);

    try {
      if (api.bitBlt(memDc, 0, 0, w, h, screenDc, left, top, _srcCopy | _captureBlt) == 0) {
        throw StateError('Win32 BitBlt failed');
      }
      bmi.ref
        ..biSize = sizeOf<_BitmapInfoHeader>()
        ..biWidth = w
        ..biHeight = -h // top-down
        ..biPlanes = 1
        ..biBitCount = 32
        ..biCompression = 0;

      final lines = api.getDIBits(memDc, bmp, 0, h, rawBuf, bmi, _dibRgbColors);
      if (lines == 0) {
        throw StateError('Win32 GetDIBits failed');
      }

      // Convert BGRA -> RGBA.
      final bgra = rawBuf.asTypedList(w * h * 4);
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < bgra.length; i += 4) {
        rgba[i] = bgra[i + 2];
        rgba[i + 1] = bgra[i + 1];
        rgba[i + 2] = bgra[i];
        rgba[i + 3] = 255;
      }

      final (scaledRgba, outW, outH) = downscaleRgba(rgba, w, h, maxEdge);
      final (keep, changed, score) = changeGate?.check(scaledRgba, outW, outH, sessionTime) ?? (true, true, 0.0);
      final pngBytes = encodeRgbaToPng(scaledRgba, outW, outH);

      return (
        frame: Frame(
          bytes: pngBytes,
          mime: 'image/png',
          width: outW,
          height: outH,
          t: sessionTime,
          seq: seq,
          display: display,
          changed: changed,
          diff: score,
          label: 'Display ${display.displayId}${display.isMain ? ' (Primary)' : ''}',
        ),
        rgba: scaledRgba,
      );
    } finally {
      api.free(rawBuf);
      api.free(bmi);
      api.selectObject(memDc, oldObj);
      api.deleteObject(bmp);
      api.deleteDC(memDc);
      api.releaseDC(0, screenDc);
    }
  }

  /// Normalizes a virtual-screen pixel coordinate to 0..65535 SendInput space.
  (int nx, int ny) _normalizeAbsolute(double x, double y) {
    final api = _api;
    final left = api.getSystemMetrics(_smXVirtualScreen);
    final top = api.getSystemMetrics(_smYVirtualScreen);
    final width = api.getSystemMetrics(_smCxVirtualScreen);
    final height = api.getSystemMetrics(_smCyVirtualScreen);
    int axis(double v, int origin, int span) {
      if (span <= 1) return 0;
      return (((v - origin) * 65535.0) / (span - 1)).round().clamp(0, 65535);
    }

    return (axis(x, left, width), axis(y, top, height));
  }

  void _setMouseInput(_WinInput inp, int flags, {int dx = 0, int dy = 0, int data = 0}) {
    inp.type = _inputMouse;
    inp.u.mi.dx = dx;
    inp.u.mi.dy = dy;
    inp.u.mi.mouseData = data & 0xFFFFFFFF;
    inp.u.mi.dwFlags = flags;
    inp.u.mi.time = 0;
    inp.u.mi.dwExtraInfo = ourInputTag;
  }

  void _setKeyInput(_WinInput inp, {int vk = 0, int scan = 0, int flags = 0}) {
    inp.type = _inputKeyboard;
    inp.u.ki.wVk = vk;
    inp.u.ki.wScan = scan;
    inp.u.ki.dwFlags = flags;
    inp.u.ki.time = 0;
    inp.u.ki.dwExtraInfo = ourInputTag;
  }

  void _dispatchInputs(List<void Function(_WinInput)> builders) {
    if (builders.isEmpty) return;
    final api = _api;
    final arr = api.alloc<_WinInput>(builders.length * sizeOf<_WinInput>());
    try {
      for (var i = 0; i < builders.length; i++) {
        builders[i]((arr + i).ref);
      }
      final sent = api.sendInput(builders.length, arr, sizeOf<_WinInput>());
      if (sent != builders.length) {
        throw StateError('SendInput sent $sent/${builders.length} events (target window may be elevated / UIPI)');
      }
    } finally {
      api.free(arr);
    }
  }

  /// Injects one [OSEvent] via Win32 SendInput (tagged with [ourInputTag]).
  void postEvent(OSEvent e) {
    if (e.kind == 'sleep') {
      sleep(Duration(milliseconds: e.ms));
      return;
    }
    ensureDpiAware();
    final api = _api;
    final builders = <void Function(_WinInput)>[];

    if (e.kind == 'mouse_move' ||
        e.kind == 'mouse_drag' ||
        e.kind == 'mouse_down' ||
        e.kind == 'mouse_up' ||
        e.kind == 'scroll') {
      if (e.x != null && e.y != null) {
        final (nx, ny) = _normalizeAbsolute(e.x!, e.y!);
        builders.add((inp) => _setMouseInput(
              inp,
              _mouseMove | _mouseAbsolute | _mouseVirtualDesk,
              dx: nx,
              dy: ny,
            ));
      }
      if (e.kind == 'mouse_down') {
        final flag = switch (e.button) {
          'right' => _mouseRightDown,
          'middle' => _mouseMiddleDown,
          _ => _mouseLeftDown,
        };
        builders.add((inp) => _setMouseInput(inp, flag));
      } else if (e.kind == 'mouse_up') {
        final flag = switch (e.button) {
          'right' => _mouseRightUp,
          'middle' => _mouseMiddleUp,
          _ => _mouseLeftUp,
        };
        builders.add((inp) => _setMouseInput(inp, flag));
      } else if (e.kind == 'scroll') {
        if (e.dy != 0) {
          builders.add((inp) => _setMouseInput(inp, _mouseWheel, data: e.dy * _wheelDelta));
        }
        if (e.dx != 0) {
          builders.add((inp) => _setMouseInput(inp, _mouseHWheel, data: -e.dx * _wheelDelta));
        }
      }
      _dispatchInputs(builders);
      return;
    }

    if (e.kind == 'key_down' || e.kind == 'key_up') {
      final vk = windowsVkNames[e.key ?? ''];
      if (vk == null) throw ArgumentError('Unavailable key on Windows: ${e.key}');
      final scan = api.mapVirtualKeyW(vk, 0) & 0xFF;
      var flags = e.kind == 'key_up' ? _keyUp : 0;
      if (windowsExtendedVks.contains(vk)) flags |= _keyExtended;
      builders.add((inp) => _setKeyInput(inp, vk: vk, scan: scan, flags: flags));
      _dispatchInputs(builders);
      return;
    }

    if (e.kind == 'unicode') {
      final text = (e.text ?? '').replaceAll('\r\n', '\n');
      for (final unit in text.codeUnits) {
        if (unit == 10 || unit == 13 || unit == 9) {
          final vk = unit == 9 ? windowsVkNames['tab']! : windowsVkNames['return']!;
          final scan = api.mapVirtualKeyW(vk, 0) & 0xFF;
          builders.add((inp) => _setKeyInput(inp, vk: vk, scan: scan, flags: 0));
          builders.add((inp) => _setKeyInput(inp, vk: vk, scan: scan, flags: _keyUp));
        } else {
          builders.add((inp) => _setKeyInput(inp, scan: unit, flags: _keyUnicode));
          builders.add((inp) => _setKeyInput(inp, scan: unit, flags: _keyUnicode | _keyUp));
        }
      }
      _dispatchInputs(builders);
      return;
    }

    throw ArgumentError('Unknown event kind ${e.kind}');
  }

  bool isEscapeDown() {
    if (!Platform.isWindows) return false;
    return (_api.getAsyncKeyState(_vkEscape) & 0x8000) != 0;
  }

  int lastInputTick() {
    if (!Platform.isWindows) return 0;
    final api = _api;
    final info = api.alloc<_LastInputInfo>(sizeOf<_LastInputInfo>());
    try {
      info.ref.cbSize = sizeOf<_LastInputInfo>();
      if (api.getLastInputInfo(info) == 0) return 0;
      return info.ref.dwTime;
    } finally {
      api.free(info);
    }
  }

  /// Safely opens a validated URL, common Windows folder, or local app name.
  Future<String> openTarget(String target) async {
    final trimmed = target.trim();
    final err = linkError(trimmed);
    if (err != null) throw ArgumentError(err);

    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('mailto:')) {
      await Process.start('cmd', ['/c', 'start', '', trimmed], runInShell: false);
      return 'Opened link $trimmed';
    }

    final userProfile = Platform.environment['USERPROFILE'] ?? '';
    final folders = {
      'downloads': '$userProfile\\Downloads',
      'documents': '$userProfile\\Documents',
      'desktop': '$userProfile\\Desktop',
      'pictures': '$userProfile\\Pictures',
    };
    final folderPath = folders[trimmed.toLowerCase()];
    if (folderPath != null && await Directory(folderPath).exists()) {
      await Process.start('explorer.exe', [folderPath], runInShell: false);
      return 'Opened folder $folderPath';
    }

    const appMap = {
      'notepad': 'notepad.exe',
      'calculator': 'calc.exe',
      'calc': 'calc.exe',
      'paint': 'mspaint.exe',
      'mspaint': 'mspaint.exe',
      'explorer': 'explorer.exe',
      'file explorer': 'explorer.exe',
      'edge': 'msedge.exe',
      'microsoft edge': 'msedge.exe',
      'chrome': 'chrome.exe',
      'google chrome': 'chrome.exe',
      'firefox': 'firefox.exe',
      'terminal': 'wt.exe',
      'windows terminal': 'wt.exe',
      'powershell': 'powershell.exe',
      'cmd': 'cmd.exe',
      'code': 'code',
      'vs code': 'code',
      'visual studio code': 'code',
    };
    final exe = appMap[trimmed.toLowerCase()] ?? trimmed;
    await Process.start(exe, const [], runInShell: false, mode: ProcessStartMode.detached);
    return 'Launched $exe';
  }
}

/// Watches for double-Esc (kill switch) and user mouse/keyboard interruption during Drive mode.
class KillSwitchMonitor {
  Timer? _timer;
  bool _stopped = false;
  bool _userInterrupted = false;
  String? _reason;
  bool _escWasDown = false;
  DateTime? _lastEscDown;
  (double x, double y)? expectedPointer;
  bool suppressMoveCheck = false;

  bool get stopped => _stopped;
  bool get userInterrupted => _userInterrupted;
  String? get reason => _reason;

  void start({required void Function(String reason) onTriggered}) {
    stop();
    _stopped = false;
    _userInterrupted = false;
    _reason = null;
    _escWasDown = false;
    _lastEscDown = null;

    if (!Platform.isWindows) return;
    final platform = Win32Platform.instance;

    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (_stopped) return;
      final escDown = platform.isEscapeDown();
      if (escDown && !_escWasDown) {
        final now = DateTime.now();
        if (_lastEscDown != null && now.difference(_lastEscDown!).inMilliseconds <= 1000) {
          trigger('Stopped by double Esc kill switch');
          onTriggered(_reason!);
          return;
        }
        _lastEscDown = now;
      }
      _escWasDown = escDown;

      if (!suppressMoveCheck && expectedPointer != null) {
        final (cx, cy) = platform.cursorPosition();
        final dx = (cx - expectedPointer!.$1).abs();
        final dy = (cy - expectedPointer!.$2).abs();
        if (dx > 24 || dy > 24) {
          _userInterrupted = true;
          trigger('Paused: you moved the mouse');
          onTriggered(_reason!);
        }
      }
    });
  }

  void trigger(String why) {
    _stopped = true;
    _reason = why;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
