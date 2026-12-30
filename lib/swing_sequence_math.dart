import 'dart:math' as math;

/// Requested sample times, not original frame indices or exact seek times.
List<int> sampleTimes(int startMs, int endMs, {int intervalMs = 80, int maxSamples = 100}) {
  if (startMs < 0 || endMs <= startMs || intervalMs <= 0 || maxSamples <= 0) return const [];
  return [for (var t = startMs; t < endMs && (t-startMs) ~/ intervalMs < maxSamples; t += intervalMs) t];
}

/// Vertical lead-wrist height relative to the hip center, in projected torso
/// lengths. Missing signals are null; they must not be silently interpolated.
class WristSample {
  final int timeMs;
  final double? height;
  const WristSample(this.timeMs, this.height);
}

class CandidateResult {
  final Map<String, int> phases;
  final String reason;
  const CandidateResult(this.phases, this.reason);
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final n = sorted.length;
  return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
}

/// Experimental face-on, single full-swing heuristic. There is no club/ball
/// detection: P7 is a return-to-address-height proxy, not contact detection.
/// P2/P3/P5/P6/P8 are kept manual. Thresholds need real-video calibration.
CandidateResult estimateCandidates(List<WristSample> samples) {
  const invalid = CandidateResult({}, '유효한 스윙 구간을 확인하지 못했습니다. 수동 마킹을 사용하세요.');
  if (samples.length < 14) return invalid;
  for (var i=1; i<samples.length; i++) {
    if (samples[i].timeMs <= samples[i-1].timeMs) return invalid;
  }
  final valid = samples.where((s)=>s.height != null && s.height!.isFinite).length;
  if (valid / samples.length < .75) {
    return const CandidateResult({}, '관절 검출이 부족합니다. 전신이 보이는 정면 영상을 사용하세요.');
  }
  final first = samples.take(4).map((s)=>s.height).toList();
  if (first.any((v)=>v==null || !v.isFinite)) return invalid;
  final base = _median(first.cast<double>());
  if (first.any((v)=>(v!-base).abs()>.18)) {
    return const CandidateResult({}, '선택 구간 처음에 정지된 어드레스 자세가 필요합니다.');
  }
  // Use median of adjacent available samples only, never across gaps.
  final values = List<double?>.generate(samples.length, (i) {
    final current=samples[i].height;
    if(current==null || !current.isFinite) return null;
    if(i==0 || i==samples.length-1) return current-base;
    final a=samples[i-1].height, b=samples[i+1].height;
    if(a==null || !a.isFinite || b==null || !b.isFinite) return current-base;
    return _median([a,current,b])-base;
  });
  int? onset, top, ret;
  for (var i=4;i<values.length-1;i++) {
    if ((values[i]??-1)>.22 && (values[i+1]??-1)>.22) {onset=i;break;}
  }
  if(onset==null) return invalid;
  var maximum=-double.infinity;
  var peak=onset;
  var missingRun=0;
  for(var i=onset;i<values.length;i++){
    final v=values[i];
    if(v==null){if(++missingRun>1)return invalid;continue;}
    missingRun=0;
    if(v>maximum){maximum=v;peak=i;}
    final ascent=samples[peak].timeMs-samples[onset].timeMs;
    final descent=samples[i].timeMs-samples[peak].timeMs;
    if(maximum>=.65 && ascent>=240 && ascent<=2600 && descent>=120 && descent<=1400 && v.abs()<=.28){
      top=peak;ret=i;break;
    }
    if(samples[i].timeMs-samples[onset].timeMs>4000)break;
  }
  if(top==null || ret==null) return invalid;
  final address=math.max(0,onset-1);
  if(samples[top].timeMs-samples[address].timeMs<320)return invalid;
  return CandidateResult(
    {'P1':samples[address].timeMs,'P4':samples[top].timeMs,'P7':samples[ret].timeMs},
    '정면 영상의 손목 높이 변화 기반 후보입니다. P7은 타격 순간이 아닌 어드레스 높이 복귀 후보입니다.'
  );
}
