import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Ffi extends Fake implements FFI {
  @override
  final sessionId = UuidValue('00000000-0000-0000-0000-000000000000');
}

class _Canvas extends CanvasModel {
  _Canvas(super.parent);

  @override
  Size getSize() => const Size(400, 280);

  @override
  double getAdjustY() => 40;
}

void main() {
  testWidgets('Keyboard preserves zoom and shifts only to reveal the input',
      (tester) async {
    final ffi = _Ffi();
    final canvas = _Canvas(WeakReference<FFI>(ffi));
    canvas.update(-400, -500, 2);
    canvas.saveMobileOffsetBeforeSoftKeyboard();

    canvas.mobileFocusCanvasCursor(inputPosition: const Offset(300, 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(Offset(canvas.x, canvas.y), const Offset(-400, -500));

    canvas.mobileFocusCanvasCursor(inputPosition: const Offset(300, 430));
    await tester.pump(const Duration(milliseconds: 100));
    expect(Offset(canvas.x, canvas.y), const Offset(-400, -604));
    expect(canvas.scale, 2);

    canvas.restoreMobileOffsetAfterSoftKeyboard();
    await tester.pump(const Duration(milliseconds: 100));
    expect(Offset(canvas.x, canvas.y), const Offset(-400, -500));
    expect(canvas.scale, 2);
  });
}
