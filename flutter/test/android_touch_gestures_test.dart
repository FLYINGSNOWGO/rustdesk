import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/widgets/android_touch_gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final actions = <Object>[];

  Future<void> mount(WidgetTester tester,
      {bool canPan = false,
      Future<bool> Function()? moveResult,
      Future<void> Function()? scrollResult}) async {
    actions.clear();
    await tester.pumpWidget(AndroidTouchGestures(
      move: (point) async {
        actions.add(point);
        return moveResult == null ? true : await moveResult();
      },
      click: (right) async => actions.add(right ? 'right' : 'left'),
      leftDown: () async => actions.add('down'),
      leftUp: () async => actions.add('up'),
      scroll: (steps) async {
        actions.add(steps);
        await scrollResult?.call();
      },
      zoom: (scale, focus) => actions.add(scale),
      canPanCanvas: () => canPan,
      panCanvas: (delta) => actions.add(delta),
      child: const ColoredBox(color: Color(0xff000000)),
    ));
  }

  const firstPoint = Offset(100, 100);
  const secondPoint = Offset(140, 100);
  const hold = Duration(milliseconds: 600);

  testWidgets('Quick swipes pan the canvas along both axes', (tester) async {
    await mount(tester, canPan: true);
    final swipe = await tester.startGesture(firstPoint);
    await swipe.moveBy(const Offset(0, -4));
    await swipe.moveBy(const Offset(0, -16));
    await swipe.moveBy(const Offset(10, 15), timeStamp: hold);
    await swipe.up(timeStamp: hold);
    await tester.pump();
    expect(actions, [const Offset(0, -20), const Offset(10, 15)]);

    actions.clear();
    final drag = await tester.startGesture(firstPoint);
    await drag.moveTo(secondPoint, timeStamp: hold);
    await drag.up(timeStamp: hold);
    await tester.pump();
    expect(actions, [firstPoint, 'down', secondPoint, 'up']);
  });

  testWidgets('Horizontal movement still drags when the canvas fits',
      (tester) async {
    await mount(tester);
    final drag = await tester.startGesture(firstPoint);
    await drag.moveTo(secondPoint);
    await drag.up();
    await tester.pump();
    expect(actions, [firstPoint, 'down', secondPoint, 'up']);
  });

  testWidgets('Taps, long presses and drags send distinct mouse events',
      (tester) async {
    await mount(tester);
    await tester.tapAt(firstPoint);
    final longPress = await tester.startGesture(firstPoint);
    await longPress.up(timeStamp: hold);
    final drag = await tester.startGesture(firstPoint);
    const destination = Offset(100, 128);
    await drag.moveTo(destination, timeStamp: hold);
    await drag.cancel();
    await tester.pump();
    expect(actions, [
      firstPoint,
      'left',
      firstPoint,
      'right',
      firstPoint,
      'down',
      destination,
      'up',
    ]);
  });

  testWidgets('Held finger targets the second tap, paired tap uses midpoint',
      (tester) async {
    await mount(tester);
    final held = await tester.startGesture(firstPoint);
    final tap = await tester.createGesture();
    await tap.down(secondPoint, timeStamp: hold);
    await tap.up(timeStamp: const Duration(milliseconds: 650));
    await held.up(timeStamp: const Duration(milliseconds: 700));

    final a = await tester.startGesture(firstPoint);
    final b = await tester.startGesture(secondPoint);
    await a.up();
    await b.up();
    await tester.pump();
    expect(actions, [secondPoint, 'right', const Offset(120, 100), 'right']);
  });

  testWidgets('Parallel swipes follow the scrollbar and pinches only zoom',
      (tester) async {
    await mount(tester, canPan: true);
    var a = await tester.startGesture(firstPoint);
    var b = await tester.startGesture(secondPoint);
    await a.moveBy(const Offset(0, 24));
    await b.moveBy(const Offset(0, 24));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pump();
    expect(actions, [const Offset(120, 100), -1]);

    actions.clear();
    a = await tester.startGesture(firstPoint);
    b = await tester.startGesture(secondPoint);
    await a.moveBy(const Offset(0, -24));
    await b.moveBy(const Offset(0, -24));
    await tester.pump();
    await a.up();
    await b.up();
    expect(actions, [const Offset(120, 100), 1]);

    actions.clear();
    a = await tester.startGesture(firstPoint);
    b = await tester.startGesture(secondPoint);
    await a.moveBy(const Offset(-10, 0));
    await b.moveBy(const Offset(10, 0));
    await b.up();
    await a.up();
    await tester.pump();
    expect(actions, [1.5]);
  });

  testWidgets('A slow wheel send does not queue more scrolling',
      (tester) async {
    final wheel = Completer<void>();
    await mount(tester, scrollResult: () => wheel.future);
    final a = await tester.startGesture(firstPoint);
    final b = await tester.startGesture(secondPoint);
    await a.moveBy(const Offset(0, 96));
    await b.moveBy(const Offset(0, 96));
    await tester.pump();
    expect(actions, [const Offset(120, 100), -1]);
    await a.moveBy(const Offset(0, 96), timeStamp: hold);
    await b.moveBy(const Offset(0, 96), timeStamp: hold);
    await a.up();
    await b.up();
    wheel.complete();
    await tester.pump();
    expect(actions, [const Offset(120, 100), -1]);
  });

  testWidgets('Lifting while aiming cancels the pending wheel step',
      (tester) async {
    final move = Completer<bool>();
    await mount(tester, moveResult: () => move.future);
    final a = await tester.startGesture(firstPoint);
    final b = await tester.startGesture(secondPoint);
    await a.moveBy(const Offset(0, -24));
    await b.moveBy(const Offset(0, -24));
    await tester.pump();
    expect(actions, [const Offset(120, 100)]);
    await b.cancel();
    await a.up();
    move.complete(true);
    await tester.pump();
    expect(actions, [const Offset(120, 100)]);
  });

  testWidgets(
      'Mouse input and a cancelled two-finger tap send no touch commands',
      (tester) async {
    await mount(tester);
    final mouse =
        await tester.startGesture(firstPoint, kind: PointerDeviceKind.mouse);
    await mouse.up();
    final a = await tester.startGesture(firstPoint);
    final b = await tester.startGesture(secondPoint);
    await a.up();
    await b.cancel();
    await tester.pump();
    expect(actions, isEmpty);
  });
}
