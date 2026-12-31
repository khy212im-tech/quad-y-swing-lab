import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_capture_model.dart';

void address(SwingCaptureDetector d, [int start = 0]) {
  for (var t = start; t <= start + 800; t += 100) {
    d.add(t, -.3 + (t ~/ 100 % 2) * .02);
  }
}

void swing(SwingCaptureDetector d) {
  final samples = [0.02, 0.10, 0.30, 0.55, 0.75, 0.90, 0.55, 0.05, -.28];
  for (var i = 0; i < samples.length; i++) {
    d.add(900 + i * 100, samples[i]);
  }
}

void main() {
  test('quiet low wrist first, then rise and return, then post-roll', () {
    final d = SwingCaptureDetector();
    address(d);
    expect(d.stage, CaptureStage.ready);
    swing(d);
    expect(d.stage, CaptureStage.finishing);
    expect(d.returnMs, greaterThan(d.peakMs!));
    expect(d.peakMs, greaterThan(d.onsetMs!));
    d.tick(d.returnMs! + 1199);
    expect(d.stage, CaptureStage.finishing);
    d.tick(d.returnMs! + 1200);
    expect(d.stage, CaptureStage.complete);
  });
  test('stationary raised wrist does not arm', () {
    final d = SwingCaptureDetector();
    for (var t = 0; t < 2000; t += 100) { d.add(t, .8); }
    expect(d.stage, CaptureStage.searching);
  });
  test('waggle does not trigger completion', () {
    final d = SwingCaptureDetector();
    address(d);
    for(var t = 900; t < 3500; t += 100) { d.add(t, -.25 + .10 * (t ~/ 100 % 2)); }
    expect(d.stage, CaptureStage.ready);
    expect(d.returnMs, isNull);
  });
  test('missing landmarks reset an armed window', () {
    final d = SwingCaptureDetector();
    address(d);
    d.add(1000, null);
    d.tick(1400);
    expect(d.stage, CaptureStage.searching);
    expect(d.returnMs, isNull);
  });
  test('unstable address and invalid time cannot arm', () {
    final d = SwingCaptureDetector();
    for(var t = 0; t < 2000; t += 100) { d.add(t, t ~/ 100 % 2 == 0 ? -.8 : .2); }
    d.add(1900, -.3);
    d.add(1800, -.3);
    expect(d.stage, CaptureStage.searching);
  });
  test('incomplete swing times out without candidate', () {
    final d = SwingCaptureDetector();
    address(d);
    for (var t = 900; t < 5600; t += 100) { d.add(t, .8); }
    expect(d.stage, CaptureStage.searching);
    expect(d.returnMs, isNull);
  });
  test('invalid values never arm', () {
    final d = SwingCaptureDetector();
    for(var t=0; t<2000; t+=100) { d.add(t, double.nan); }
    expect(d.stage, CaptureStage.searching);
  });
}
