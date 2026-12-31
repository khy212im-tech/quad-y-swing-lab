import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:video_player/video_player.dart';

import 'swing_capture_model.dart';
import 'swing_store.dart';

const _accent = Color(0xffb9f34d);
const _muted = Color(0xffa7b3bb);
const _limitMs = 30000;
const _sampleMs = 120;

/// A local, explicitly armed, single-attempt camera session. The entire
/// temporary recording is retained on Save (not cut at approximate times).
class SwingCapturePage extends StatefulWidget {
  final SwingStore store;
  const SwingCapturePage({super.key, required this.store});

  @override
  State<SwingCapturePage> createState() => _SwingCapturePageState();
}

class _SwingCapturePageState extends State<SwingCapturePage>
    with WidgetsBindingObserver {
  CameraController? _camera;
  PoseDetector? _detector;
  Future<void>? _inference;
  VideoPlayerController? _review;
  XFile? _draft;
  Timer? _ticker;
  final _clock = Stopwatch();
  SwingCaptureDetector _motion = SwingCaptureDetector();
  bool _disposed = false, _rightHanded = true, _preparing = false, _starting = false,
      _recording = false, _stopping = false, _saving = false,
      _interrupted = false, _auto = true, _streamError = false;
  int _lastSample = -1000, _frames = 0, _usable = 0;
  String? _error, _reason;

  bool get _busy => _preparing || _starting || _stopping || _saving;
  bool get _cameraReady => _camera?.value.isInitialized ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    if (!mounted || _busy || _recording) return;
    setState(() {
      _preparing = true;
      _interrupted = false;
      _error = null;
      _reason = null;
    });
    CameraController? candidate;
    try {
      final cameras = await availableCameras();
      final backs = cameras.where((c) => c.lensDirection == CameraLensDirection.back);
      if (backs.isEmpty) throw StateError('후면 카메라를 찾지 못했습니다.');
      if (!mounted || _interrupted) return;
      candidate = CameraController(
        backs.first,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.nv21,
      );
      await candidate.initialize();
      await candidate.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (!mounted || _interrupted) return;
      _camera = candidate;
      candidate = null;
    } catch (_) {
      if (mounted && !_interrupted) {
        _error = '카메라를 열지 못했습니다. 카메라 권한과 기기 연결 상태를 확인하세요.';
      }
    } finally {
      try { await candidate?.dispose(); } catch (_) {}
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _arm({required bool auto}) async {
    final camera = _camera;
    if (_busy || _recording || camera == null || !_cameraReady) return;
    setState(() {
      _starting = true;
      _auto = auto;
      _streamError = false;
      _error = null;
      _reason = null;
      _frames = _usable = 0;
      _lastSample = -1000;
      _motion = SwingCaptureDetector();
    });
    try {
      if (auto) {
        _detector = PoseDetector(options: PoseDetectorOptions(
          mode: PoseDetectionMode.stream, model: PoseDetectionModel.base));
      }
      // Record FIRST, then observe streamed frames: no waiting for onset
      // before starting recording, so early movement is not intentionally cut.
      _clock
        ..reset()
        ..start();
      await camera.startVideoRecording(
        onAvailable: auto ? _onFrame : null,
        enablePersistentRecording: false,
      );
      if (!mounted || _interrupted) {
        try { await _delete(await camera.stopVideoRecording()); } catch (_) {}
        await _releaseCamera();
        await _closeDetector();
        return;
      }
      setState(() => _recording = true);
      _ticker = Timer.periodic(const Duration(milliseconds: 150), (_) {
        if (!_recording || _stopping || !mounted) return;
        final elapsed = _clock.elapsedMilliseconds;
        _motion.tick(elapsed);
        if (_auto && _motion.stage == CaptureStage.complete) {
          unawaited(_stop(reason: '스윙 후보 감지 · 후속 동작까지 녹화'));
        } else if (elapsed >= _limitMs) {
          unawaited(_stop(reason: '30초 제한 · 자동 감지 미확인'));
        } else {
          setState(() {});
        }
      });
    } catch (_) {
      _clock.stop();
      if (mounted) {
        _error = auto
          ? '이 기기에서 동시 녹화·자세 추적을 시작하지 못했습니다. 다시 열고 일반 녹화를 이용하세요.'
          : '녹화를 시작하지 못했습니다. 카메라를 다시 열어 주세요.';
      }
      await _closeDetector();
      await _releaseCamera();
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _onFrame(CameraImage image) {
    if (!mounted || !_recording || _stopping || _inference != null || _streamError) return;
    final t = _clock.elapsedMilliseconds;
    if (t - _lastSample < _sampleMs) return;
    _lastSample = t;
    _frames++;
    _inference = _process(image, t).whenComplete(() { _inference = null; });
  }

  Future<void> _process(CameraImage image, int time) async {
    try {
      final detector = _detector;
      final camera = _camera;
      if (detector == null || camera == null) return;
      final input = _inputImage(image, camera.description);
      if (input == null) {
        if (mounted && _recording && !_stopping) setState(() => _streamError = true);
        return;
      }
      final poses = await detector.processImage(input);
      if (!mounted || !_recording || _stopping || _interrupted) return;
      // Do not accept an inference delivered too late as a fresh live event.
      final height = _clock.elapsedMilliseconds - time > 450 || poses.length != 1
        ? null : _height(poses.first, image.width, image.height);
      if (height != null) _usable++;
      _motion.add(time, height);
      setState(() {});
    } catch (_) {
      if (mounted && _recording && !_stopping) setState(() => _streamError = true);
    }
  }

  double? _height(Pose pose, int width, int height) {
    // ML Kit returns rotated image coordinates. Torso normalization avoids
    // estimating physical length; reject incomplete or uncertain poses.
    const keys = [
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle,
      PoseLandmarkType.leftWrist, PoseLandmarkType.rightWrist,
    ];
    final points = <PoseLandmark>[];
    for (final k in keys) {
      final p = pose.landmarks[k];
      if (p == null || p.likelihood < .55 || !p.x.isFinite || !p.y.isFinite) return null;
      points.add(p);
    }
    final sx = (points[0].x + points[1].x) / 2;
    final sy = (points[0].y + points[1].y) / 2;
    final hx = (points[2].x + points[3].x) / 2;
    final hy = (points[2].y + points[3].y) / 2;
    final torso = math.sqrt(math.pow(sx-hx, 2) + math.pow(sy-hy, 2));
    // A fixed upright portrait camera must see shoulders above hips and feet.
    if (torso < math.min(width, height)*.07 ||
        hy-sy < torso*.55 || points[4].y <= hy || points[5].y <= hy) return null;
    return (hy - points[_rightHanded ? 6 : 7].y) / torso;
  }

  Future<void> _closeDetector() async {
    final task = _inference;
    if (task != null) { try { await task; } catch (_) {} }
    final detector = _detector;
    _detector = null;
    try { await detector?.close(); } catch (_) {}
  }

  Future<void> _releaseCamera() async {
    final camera = _camera;
    _camera = null;
    try { await camera?.dispose(); } catch (_) {}
  }

  static Future<void> _delete(XFile? f) async {
    if (f == null) return;
    try { final file = File(f.path); if (await file.exists()) await file.delete(); } catch (_) {}
  }

  Future<void> _stop({required String reason, bool discard = false}) async {
    final camera = _camera;
    if (!_recording || _stopping || camera == null) return;
    _ticker?.cancel();
    _clock.stop();
    if (mounted && !_disposed) setState(() { _stopping = true; _recording = false; });
    else { _stopping = true; _recording = false; }
    XFile? file;
    try {
      file = await camera.stopVideoRecording();
    } catch (_) {
      if (mounted) _error = '녹화 파일을 생성하지 못했습니다. 다시 촬영해 주세요.';
    } finally {
      await _closeDetector();
      await _releaseCamera();
    }
    try {
      if (discard || !mounted || _disposed || _interrupted || file == null) {
        await _delete(file);
        return;
      }
      final review = VideoPlayerController.file(File(file.path));
      try {
        await review.initialize();
        if (!mounted || _interrupted || review.value.duration.inMilliseconds <= 0) {
          await review.dispose();
          await _delete(file);
          return;
        }
        _draft = file;
        _review = review;
        review.addListener(_refreshReview);
        _reason = reason;
      } catch (_) {
        await review.dispose();
        await _delete(file);
        if (mounted) _error = '녹화한 영상을 재생하지 못했습니다. 다시 촬영해 주세요.';
      }
    } finally {
      if (mounted && !_disposed) setState(() => _stopping = false);
    }
  }

  void _refreshReview() { if (mounted) setState(() {}); }

  Future<void> _dropReview() async {
    final review = _review;
    final draft = _draft;
    _review = null;
    _draft = null;
    if (review != null) {
      review.removeListener(_refreshReview);
      try { await review.dispose(); } catch (_) {}
    }
    await _delete(draft);
  }

  Future<void> _retry() async {
    if (_busy || _recording) return;
    setState(() => _stopping = true);
    await _dropReview();
    await _releaseCamera();
    if (!mounted) return;
    setState(() => _stopping = false);
    await _prepare();
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _busy) return;
    setState(() => _saving = true);
    try {
      await _review?.pause();
      final record = await widget.store.add(draft);
      await _dropReview();
      if (mounted) {
        setState(() => _saving = false);
        Navigator.pop(context, record);
      }
    } catch (_) {
      if (mounted) setState(() => _error = '저장하지 못했습니다. 공간을 확인하고 다시 시도하세요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.inactive &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached) return;
    if (_review != null) { unawaited(_review!.pause()); return; }
    if (_interrupted || (_preparing && state == AppLifecycleState.inactive)) return;
    _interrupted = true;
    if (mounted) setState(() => _error = '촬영이 중단되었습니다. 카메라를 다시 열어 주세요.');
    if (_recording) {
      unawaited(_stop(reason: '촬영 중단', discard: true));
    } else if (!_starting && !_stopping) {
      unawaited(_releaseCamera());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _interrupted = true;
    _ticker?.cancel();
    if (_recording && !_stopping) {
      unawaited(_stop(reason: '종료', discard: true));
    } else if (!_starting && !_stopping) {
      unawaited(_releaseCamera());
      unawaited(_closeDetector());
    }
    unawaited(_dropReview());
    super.dispose();
  }

  String get _status {
    if (!_auto) return '일반 녹화 중';
    if (_streamError || (_clock.elapsedMilliseconds > 3000 && _frames == 0)) {
      return '자동 감지 불가 · 직접 종료해 주세요';
    }
    switch (_motion.stage) {
      case CaptureStage.searching:
        return '전신을 맞추고 어드레스에서 잠시 멈춰 주세요';
      case CaptureStage.ready:
        return '준비 자세 후보 확인 · 스윙하세요';
      case CaptureStage.backswing:
        return '스윙 움직임 후보 감지 중';
      case CaptureStage.finishing:
      case CaptureStage.complete:
        return '후속 동작 녹화 중';
    }
  }

  Widget _cameraPreview() {
    final camera = _camera;
    if (camera == null || !_cameraReady) {
      return const AspectRatio(aspectRatio: 3/4,
        child: Center(child: Icon(Icons.videocam_off_outlined, size: 48, color: _muted)));
    }
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 390),
      child: AspectRatio(aspectRatio: 1 / camera.value.aspectRatio,
        child: Stack(fit: StackFit.expand, children: [
          CameraPreview(camera),
          IgnorePointer(child: CustomPaint(painter: _FramingGuide())),
          if (_recording) Positioned(top: 12, left: 12,
            child: Container(padding: const EdgeInsets.all(8),
              color: Colors.black54, child: const Text('● REC', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)))),
        ])),
    ));
  }

  Widget _reviewPanel(VideoPlayerController player) {
    final value = player.value;
    final end = value.duration.inMilliseconds;
    final pos = value.position.inMilliseconds.clamp(0, end).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_reason ?? '녹화 완료', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 390),
        child: AspectRatio(aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 1,
          child: VideoPlayer(player)))),
      Slider(value: pos, max: math.max(1, end).toDouble(),
        onChanged: _busy ? null : (v) { unawaited(player.seekTo(Duration(milliseconds: v.round()))); }),
      OutlinedButton.icon(onPressed: _busy ? null : () async {
        if (value.isPlaying) { await player.pause(); }
        else { if (value.position >= value.duration) await player.seekTo(Duration.zero); await player.play(); }
      }, icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow), label: Text(value.isPlaying ? '일시정지' : '미리보기')),
      const SizedBox(height: 8),
      const Text('영상을 확인 후 저장하세요. 녹화 시작부터 종료까지 원본 클립 전체를 기기에 저장합니다.', style: TextStyle(color: _muted)),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: Text(_saving ? '저장 중…' : '저장하고 분석')),
      OutlinedButton(onPressed: _busy ? null : _retry, child: const Text('삭제하고 다시 촬영')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final critical = _recording || _busy;
    final seconds = (_clock.elapsedMilliseconds / 1000).clamp(0, 30);
    return PopScope(
      canPop: !critical,
      child: Scaffold(
        appBar: AppBar(title: const Text('자동 스윙 촬영'), automaticallyImplyLeading: !critical),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_review != null) _reviewPanel(_review!)
          else ...[
            _cameraPreview(),
            const SizedBox(height: 12),
            if (_recording) ...[
              Text(_status, style: const TextStyle(color: _accent, fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: seconds/30),
              Text('${seconds.toStringAsFixed(1)} / 30초 · 유효 자세 $_usable', style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => _stop(reason: '수동 종료'), icon: const Icon(Icons.stop), label: const Text('녹화 종료 · 미리보기')),
              OutlinedButton(onPressed: () => _stop(reason: '취소', discard: true), child: const Text('취소 · 영상 삭제')),
            ] else if (_busy) ...[
              const Center(child: CircularProgressIndicator()),
              const Center(child: Text('카메라 처리 중…')),
            ] else if (_cameraReady) ...[
              const Text('후면 카메라를 세로로 고정하고 정면 전신을 프레임 안에 맞추세요. 촬영 시작 뒤 어드레스에서 약 1초 멈추고 스윙하세요.'),
              const SizedBox(height: 12),
              SegmentedButton<bool>(segments: const [
                ButtonSegment(value: true, label: Text('오른손 골퍼')),
                ButtonSegment(value: false, label: Text('왼손 골퍼')),
              ], selected: {_rightHanded}, onSelectionChanged: (v) => setState(() => _rightHanded = v.first)),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => _arm(auto: true), icon: const Icon(Icons.motion_photos_auto), label: const Text('자동 감지 촬영 시작')),
              OutlinedButton.icon(onPressed: () => _arm(auto: false), icon: const Icon(Icons.videocam_outlined), label: const Text('일반 녹화 (수동 종료)')),
            ] else FilledButton(onPressed: _retry, child: const Text('카메라 다시 열기')),
            const SizedBox(height: 12),
            const Text('실험 기능 · 실제 임팩트나 클럽/볼을 감지하는 것이 아닙니다. 스윙 후보를 놓치거나 오인할 수 있으며, 최대 30초에서 자동 종료됩니다. 음성은 녹음하지 않습니다.', style: TextStyle(color: _muted, height: 1.4)),
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
        ])),
      ),
    );
  }
}

class _FramingGuide extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = _accent.withAlpha(170)..style = PaintingStyle.stroke..strokeWidth = 1.4;
    canvas.drawRect(Rect.fromLTWH(size.width*.08, size.height*.05, size.width*.84, size.height*.90), paint);
    canvas.drawLine(Offset(size.width/2,size.height*.1), Offset(size.width/2,size.height*.9), paint..color = Colors.white30);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// CameraX may label an NV21 stream as YUV420. Accept only known layouts;
/// repack native three-plane YUV420 with row/pixel-stride checks into NV21.
InputImage? _inputImage(CameraImage image, CameraDescription camera) {
  final w = image.width, h = image.height;
  if (w <= 0 || h <= 0 || w*h > 4000000) return null;
  if (Platform.isIOS) {
    if (image.format.group != ImageFormatGroup.bgra8888 || image.planes.length != 1) return null;
    final plane = image.planes.first;
    if (plane.bytesPerRow < w*4 || plane.bytes.length < plane.bytesPerRow*h) return null;
    return InputImage.fromBytes(bytes: plane.bytes, metadata: InputImageMetadata(
      size: Size(w.toDouble(), h.toDouble()),
      rotation: InputImageRotation.rotation0deg,
      format: InputImageFormat.bgra8888,
      bytesPerRow: plane.bytesPerRow,
    ));
  }
  if (!Platform.isAndroid || w.isOdd || h.isOdd) return null;
  final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
  if (rotation == null) return null;
  final expected = w*h*3~/2;
  Uint8List? bytes;
  if ((image.format.group == ImageFormatGroup.nv21 || image.format.group == ImageFormatGroup.yuv420) &&
      image.planes.length == 1 && image.planes.first.bytes.length == expected) {
    bytes = image.planes.first.bytes;
  } else if (image.format.group == ImageFormatGroup.yuv420 && image.planes.length == 3) {
    final y = image.planes[0], u = image.planes[1], v = image.planes[2];
    bool fits(Plane p, int width, int height) {
      final pixel = p.bytesPerPixel ?? 1;
      return pixel > 0 && p.bytesPerRow >= (width-1)*pixel+1 &&
        p.bytes.length >= (height-1)*p.bytesPerRow+(width-1)*pixel+1;
    }
    if (!fits(y,w,h) || !fits(u,w~/2,h~/2) || !fits(v,w~/2,h~/2)) return null;
    bytes = Uint8List(expected);
    var index = 0;
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        bytes[index++] = y.bytes[row*y.bytesPerRow+col*(y.bytesPerPixel??1)];
      }
    }
    for (var row = 0; row < h~/2; row++) {
      for (var col = 0; col < w~/2; col++) {
        bytes[index++] = v.bytes[row*v.bytesPerRow+col*(v.bytesPerPixel??1)];
        bytes[index++] = u.bytes[row*u.bytesPerRow+col*(u.bytesPerPixel??1)];
      }
    }
  }
  if (bytes == null) return null;
  return InputImage.fromBytes(bytes: bytes, metadata: InputImageMetadata(
    size: Size(w.toDouble(), h.toDouble()), rotation: rotation,
    format: InputImageFormat.nv21, bytesPerRow: w,
  ));
}
