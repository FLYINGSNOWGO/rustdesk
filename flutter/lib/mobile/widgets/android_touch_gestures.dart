import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

enum _Gesture { single, drag, pan, pair, scroll, zoom, finished }

class AndroidTouchGestures extends StatefulWidget {
  const AndroidTouchGestures({
    super.key,
    required this.child,
    required this.move,
    required this.click,
    required this.leftDown,
    required this.leftUp,
    required this.scroll,
    required this.zoom,
    required this.canPanCanvas,
    required this.panCanvas,
  });

  final Widget child;
  final Future<bool> Function(Offset) move;
  final Future<void> Function(bool right) click;
  final Future<void> Function() leftDown;
  final Future<void> Function() leftUp;
  final Future<void> Function(int) scroll;
  final void Function(double scale, Offset focus) zoom;
  final bool Function() canPanCanvas;
  final ValueChanged<Offset> panCanvas;

  @override
  State<AndroidTouchGestures> createState() => _AndroidTouchGesturesState();
}

class _AndroidTouchGesturesState extends State<AndroidTouchGestures> {
  static const _holdTime = Duration(milliseconds: 500);
  static const _chordDelay = Duration(milliseconds: 100);
  static const _slop = 8.0;
  static const _scrollStep = 24.0;
  static const _scrollInterval = Duration(milliseconds: 32);

  final _starts = <int, PointerDownEvent>{};
  final _positions = <int, Offset>{};
  _Gesture _gesture = _Gesture.finished;
  Future<void> _pending = Future<void>.value();
  bool _leftPressed = false;
  bool _scrollInFlight = false;
  bool _scrollTargetValid = false;
  Offset? _scrollTarget;
  Duration? _lastScrollTime;
  bool _pairCanTap = false;
  Offset? _pairTapPosition;
  double _scrollDistance = 0;
  double _lastSpan = 0;

  void _send(Future<void> Function() action) {
    _pending = _pending.then((_) => action()).catchError(
          (Object error, StackTrace stack) =>
              FlutterError.reportError(FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'Android touch gestures',
          )),
        );
  }

  void _click(Offset position, {required bool right}) {
    _send(() async {
      if (await widget.move(position)) await widget.click(right);
    });
  }

  void _releaseDrag() {
    _send(() async {
      if (!_leftPressed) return;
      _leftPressed = false;
      await widget.leftUp();
    });
  }

  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _pairTapPosition = null;
    _starts[event.pointer] = event;
    _positions[event.pointer] = event.localPosition;
    if (_positions.length == 1) {
      _gesture = _Gesture.single;
    } else if (_positions.length == 2) {
      if (_gesture == _Gesture.drag) _releaseDrag();
      _gesture = _Gesture.pair;
      final first = _starts.values.first.localPosition;
      _pairCanTap = (_positions.values.first - first).distance <= _slop;
      _scrollDistance = 0;
    } else {
      _gesture = _Gesture.finished;
    }
  }

  void _move(PointerMoveEvent event) {
    if (!_positions.containsKey(event.pointer)) return;
    final position = event.localPosition;
    final previous = _positions[event.pointer]!;
    _positions[event.pointer] = position;
    final start = _starts[event.pointer]!.localPosition;
    if ((position - start).distance > _slop) {
      _pairCanTap = false;
      _pairTapPosition = null;
    }

    final travelFromStart = position - start;
    if (_gesture == _Gesture.single && travelFromStart.distance > _slop) {
      if (event.timeStamp - _starts[event.pointer]!.timeStamp < _holdTime &&
          widget.canPanCanvas()) {
        _gesture = _Gesture.pan;
        widget.panCanvas(travelFromStart);
        return;
      }
      _gesture = _Gesture.drag;
      _send(() async {
        if (!await widget.move(start)) return;
        _leftPressed = true;
        await widget.leftDown();
      });
    }
    if (_gesture == _Gesture.pan) {
      widget.panCanvas(position - previous);
      return;
    }
    if (_gesture == _Gesture.drag) {
      _send(() async {
        if (_leftPressed) await widget.move(position);
      });
      return;
    }

    if (_positions.length != 2 || _gesture == _Gesture.finished) return;
    final a = _positions.values.first;
    final b = _positions.values.last;
    final startA = _starts.values.first.localPosition;
    final startB = _starts.values.last.localPosition;
    final span = (a - b).distance;
    final focus = (a + b) / 2;
    final startFocus = (startA + startB) / 2;
    if (_gesture == _Gesture.pair) {
      final startSpan = (startA - startB).distance;
      final spanDelta = (span - startSpan).abs();
      final travel = focus - startFocus;
      final dyA = a.dy - startA.dy;
      final dyB = b.dy - startB.dy;
      if (dyA * dyB > 0 &&
          travel.dy.abs() > _slop &&
          travel.dy.abs() > travel.dx.abs() &&
          travel.dy.abs() >= spanDelta) {
        _gesture = _Gesture.scroll;
        _scrollDistance = travel.dy - (position.dy - previous.dy) / 2;
        _scrollTarget = startFocus;
        _scrollTargetValid = false;
        _lastScrollTime = null;
      } else if ((a - startA).distance >= 2 &&
          (b - startB).distance >= 2 &&
          spanDelta > _slop &&
          spanDelta > travel.distance) {
        _gesture = _Gesture.zoom;
        _lastSpan = startSpan;
      }
    }
    if (_gesture == _Gesture.scroll) {
      _scrollDistance += (position.dy - previous.dy) / 2;
      final steps = (_scrollDistance / _scrollStep).truncate();
      if (steps != 0) {
        _scrollDistance -= steps * _scrollStep;
        _scrollOneStep(-steps.sign, event.timeStamp);
      }
    } else if (_gesture == _Gesture.zoom && span > 0) {
      if (_lastSpan > 0) widget.zoom(span / _lastSpan, focus);
      _lastSpan = span;
    }
  }

  void _scrollOneStep(int direction, Duration timeStamp) {
    final lastTime = _lastScrollTime;
    if (_scrollInFlight ||
        (lastTime != null && timeStamp - lastTime < _scrollInterval)) {
      return;
    }

    final contact = _starts.values.last;
    bool isCurrentScroll() =>
        mounted &&
        _gesture == _Gesture.scroll &&
        identical(_starts[contact.pointer], contact);

    // Discard wheel steps while one is pending so input cannot build up.
    _scrollInFlight = true;
    _lastScrollTime = timeStamp;
    _send(() async {
      try {
        if (!isCurrentScroll()) return;
        final target = _scrollTarget;
        if (target != null) {
          final moved = await widget.move(target);
          if (!isCurrentScroll()) return;
          _scrollTarget = null;
          _scrollTargetValid = moved;
        }
        if (_scrollTargetValid) await widget.scroll(direction);
      } finally {
        _scrollInFlight = false;
      }
    });
  }

  void _up(PointerUpEvent event) {
    final start = _starts[event.pointer];
    if (start == null) return;
    final still = (event.localPosition - start.localPosition).distance <= _slop;
    if (_gesture == _Gesture.single && still) {
      _click(event.localPosition,
          right: event.timeStamp - start.timeStamp >= _holdTime);
    } else if (_gesture == _Gesture.drag) {
      _releaseDrag();
    } else if (_gesture == _Gesture.pair && still && _pairCanTap) {
      final first = _starts.values.first;
      final second = _starts.values.last;
      final chord = second.timeStamp - first.timeStamp >= _chordDelay;
      if (event.timeStamp - second.timeStamp < _holdTime) {
        if (chord && event.pointer == second.pointer) {
          _click(event.localPosition, right: true);
        } else if (!chord) {
          _pairTapPosition = event.localPosition;
        }
      }
    } else if (_pairTapPosition != null &&
        still &&
        event.timeStamp - start.timeStamp < _holdTime) {
      _click((event.localPosition + _pairTapPosition!) / 2, right: true);
    }
    _forget(event.pointer);
  }

  void _forget(int pointer) {
    _starts.remove(pointer);
    _positions.remove(pointer);
    _gesture = _Gesture.finished;
    if (_positions.isEmpty) _pairTapPosition = null;
  }

  void _cancel(PointerCancelEvent event) {
    if (!_positions.containsKey(event.pointer)) return;
    if (_gesture == _Gesture.drag) _releaseDrag();
    _pairTapPosition = null;
    _forget(event.pointer);
  }

  @override
  void dispose() {
    if (_gesture == _Gesture.drag) _releaseDrag();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: widget.child,
      );
}
