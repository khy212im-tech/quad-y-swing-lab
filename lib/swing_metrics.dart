import 'dart:math' as math;
import 'swing_math.dart';

enum SwingMetric {
  headShift, hipShift, leadElbow, trailElbow, leadKnee, trailKnee,
  shouldersTilt, hipsTilt,
}

extension SwingMetricInfo on SwingMetric {
  bool get displacement => this==SwingMetric.headShift || this==SwingMetric.hipShift;
  String get label => switch(this) {
    SwingMetric.headShift=>'머리 좌우 이동 (코 기준)',
    SwingMetric.hipShift=>'골반 좌우 이동 (양쪽 고관절 중점)',
    SwingMetric.leadElbow=>'리드 팔꿈치',
    SwingMetric.trailElbow=>'트레일 팔꿈치',
    SwingMetric.leadKnee=>'리드 무릎',
    SwingMetric.trailKnee=>'트레일 무릎',
    SwingMetric.shouldersTilt=>'어깨선 기울기',
    SwingMetric.hipsTilt=>'골반선 기울기',
  };
  String get unit => displacement?'%':'°';
  String get shortLabel => switch(this){
    SwingMetric.headShift=>'머리 이동',
    SwingMetric.hipShift=>'골반 이동',
    SwingMetric.leadElbow=>'리드 팔꿈치',
    SwingMetric.trailElbow=>'트레일 팔꿈치',
    SwingMetric.leadKnee=>'리드 무릎',
    SwingMetric.trailKnee=>'트레일 무릎',
    SwingMetric.shouldersTilt=>'어깨 기울기',
    SwingMetric.hipsTilt=>'골반 기울기',
  };
}

/// Coordinates are normalized to each extracted image; x is scaled by the
/// image aspect ratio before Euclidean calculations. No 3D reconstruction.
class MetricPose {
  final int timeMs;
  final double? aspect;
  final Map<String,List<double>> points;
  const MetricPose(this.timeMs,this.aspect,this.points);
}

class MetricFrame {
  final int timeMs;
  final Map<SwingMetric,double> values;
  const MetricFrame(this.timeMs,this.values);
}

class PhaseMarkers {
  final int address,top,impact;
  const PhaseMarkers(this.address,this.top,this.impact);
  static PhaseMarkers? fromMarks(Map<String,int> marks,int start,int end){
    final a=marks['P1'],b=marks['P4'],c=marks['P7'];
    if(a==null||b==null||c==null||a<start||a>=b||b>=c||c>=end)return null;
    return PhaseMarkers(a,b,c);
  }
  int get backswingMs=>top-address;
  int get downswingMs=>impact-top;
  double get tempo=>backswingMs/downswingMs;
  /// Phase-normalized progress (P1=0, P4=1, P7=2).
  double? progress(int t){
    if(t<address||t>impact)return null;
    return t<=top?(t-address)/backswingMs:1+(t-top)/downswingMs;
  }
}

const metricSampleToleranceMs=80;

class MetricReport {
  final bool faceOn,rightHanded;
  final int start,end;
  final List<MetricFrame> frames;
  final Map<String,int> marks;
  final PhaseMarkers? alignment;
  final int? baselineTimeMs;
  const MetricReport(this.faceOn,this.rightHanded,this.start,this.end,this.frames,this.marks,this.alignment,this.baselineTimeMs);
  List<MetricFrame> get window=>alignment==null?frames:frames.where((f)=>alignment!.progress(f.timeMs)!=null).toList();
  MetricFrame? nearest(int t){
    if(t<start||t>=end)return null;
    return nearestSample(frames,t,(f)=>f.timeMs);
  }
  MetricFrame? atPhase(String key){final t=marks[key];return t==null?null:nearest(t);}
  int coverage(SwingMetric key)=>window.where((f)=>f.values.containsKey(key)).length;
  /// Max absolute sampled deviation versus address only between the verified
  /// P1 and P7 sample endpoints. Low sample coverage is deliberately withheld.
  double? maxDisplacement(SwingMetric key){
    if(!key.displacement||alignment==null||baselineTimeMs==null)return null;
    final a=nearest(alignment!.address),b=nearest(alignment!.impact);
    if(a==null||b==null||!a.values.containsKey(key)||!b.values.containsKey(key))return null;
    final eligible=frames.where((f)=>f.timeMs>=a.timeMs&&f.timeMs<=b.timeMs).toList();
    final values=eligible.map((p)=>p.values[key]).whereType<double>().toList();
    if(eligible.length<3||values.length<3||values.length/eligible.length<.7)return null;
    return values.map((v)=>v.abs()).reduce((a,b)=>math.max(a,b));
  }
}

T? nearestSample<T>(List<T> samples,int time,int Function(T) getTime,{int toleranceMs=metricSampleToleranceMs}){
  T? nearest;
  var distance=toleranceMs+1;
  for(final s in samples){
    final d=(getTime(s)-time).abs();
    if(d<distance){distance=d;nearest=s;}
  }
  return distance<=toleranceMs?nearest:null;
}

class _Point {
  final double x,y;
  const _Point(this.x,this.y);
  double distance(_Point other)=>math.sqrt(math.pow(x-other.x,2)+math.pow(y-other.y,2));
}
_Point? _point(MetricPose pose,String key){
  final a=pose.aspect,p=pose.points[key];
  if(a==null||!a.isFinite||a<=0||p==null||p.length!=2||p.any((x)=>!x.isFinite||x<0||x>1))return null;
  return _Point(p[0]*a,p[1]);
}
_Point? _mid(_Point? a,_Point? b)=>a==null||b==null?null:_Point((a.x+b.x)/2,(a.y+b.y)/2);
_Point? _hips(MetricPose p)=>_mid(_point(p,'leftHip'),_point(p,'rightHip'));
_Point? _shoulders(MetricPose p)=>_mid(_point(p,'leftShoulder'),_point(p,'rightShoulder'));
double? _torso(MetricPose p){
  final a=_shoulders(p),b=_hips(p);
  if(a==null||b==null)return null;
  final n=a.distance(b);
  return n>=.06&&n.isFinite?n:null;
}

double? _angle(MetricPose p,String a,String b,String c,double? torso){
  final x=_point(p,a),y=_point(p,b),z=_point(p,c);
  if(x==null||y==null||z==null)return null;
  final minimum=math.max(.012,(torso??0)*.07);
  if(x.distance(y)<minimum||z.distance(y)<minimum)return null;
  return interiorAngle(x.x,x.y,y.x,y.y,z.x,z.y);
}

double? _tilt(MetricPose p,String a,String b,double? torso){
  final x=_point(p,a),y=_point(p,b);
  if(x==null||y==null||x.distance(y)<math.max(.012,(torso??0)*.07))return null;
  return lineTilt(x.x,x.y,y.x,y.y);
}

MetricReport buildMetricReport({
  required List<MetricPose> samples, required bool faceOn,required bool rightHanded,
  required int start,required int end,required Map<String,int> appliedMarks,
}){
  final poses=samples.where((p)=>p.timeMs>=start&&p.timeMs<end).toList()..sort((a,b)=>a.timeMs.compareTo(b.timeMs));
  final marks=Map<String,int>.from(appliedMarks);
  final p1=marks['P1'];
  final base=faceOn&&p1!=null&&p1>=start&&p1<end?nearestSample(poses,p1,(p)=>p.timeMs):null;
  final scale=base==null?null:_torso(base);
  final baseHead=base==null?null:_point(base,'nose'),baseHip=base==null?null:_hips(base);
  final baseAspect=base?.aspect;
  final baselineTime=scale!=null?base?.timeMs:null;
  final lead=rightHanded?'left':'right',trail=rightHanded?'right':'left';
  final frames=<MetricFrame>[];
  for(final p in poses){
    final values=<SwingMetric,double>{};
    void add(SwingMetric key,double? v){if(v!=null&&v.isFinite)values[key]=v;}
    final torso=_torso(p);
    add(SwingMetric.leadElbow,_angle(p,'${lead}Shoulder','${lead}Elbow','${lead}Wrist',torso));
    add(SwingMetric.trailElbow,_angle(p,'${trail}Shoulder','${trail}Elbow','${trail}Wrist',torso));
    add(SwingMetric.leadKnee,_angle(p,'${lead}Hip','${lead}Knee','${lead}Ankle',torso));
    add(SwingMetric.trailKnee,_angle(p,'${trail}Hip','${trail}Knee','${trail}Ankle',torso));
    add(SwingMetric.shouldersTilt,_tilt(p,'leftShoulder','rightShoulder',torso));
    add(SwingMetric.hipsTilt,_tilt(p,'leftHip','rightHip',torso));
    if(faceOn&&scale!=null&&baseAspect!=null&&p.aspect!=null&&((p.aspect!/baseAspect)-1).abs()<.03){
      final nose=_point(p,'nose'),hip=_hips(p);
      if(nose!=null&&baseHead!=null)add(SwingMetric.headShift,(nose.x-baseHead.x)*100/scale);
      if(hip!=null&&baseHip!=null)add(SwingMetric.hipShift,(hip.x-baseHip.x)*100/scale);
    }
    frames.add(MetricFrame(p.timeMs,values));
  }
  return MetricReport(faceOn,rightHanded,start,end,frames,marks,PhaseMarkers.fromMarks(marks,start,end),baselineTime);
}

/// Comparisons use a shared camera view and handedness, and independently
/// confirmed phase landmarks. These checks cannot verify camera placement.
bool compatibleReports(MetricReport a,MetricReport b)=>
  a.faceOn==b.faceOn&&a.rightHanded==b.rightHanded&&a.alignment!=null&&b.alignment!=null;
