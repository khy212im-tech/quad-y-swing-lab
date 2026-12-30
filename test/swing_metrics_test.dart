import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_metrics.dart';

MetricPose pose(int t,{double shift=.0,double aspect=2,bool missing=false}){
  final points=<String,List<double>>{
    'nose':[.50+shift,.2],
    'leftShoulder':[.45,.3],'rightShoulder':[.55,.3],
    'leftHip':[.46+shift,.5],'rightHip':[.54+shift,.5],
    'leftElbow':[.40,.3],'leftWrist':[.40,.4],
    'rightElbow':[.6,.3],'rightWrist':[.65,.3],
    'leftKnee':[.46,.65],'leftAnkle':[.46,.80],
    'rightKnee':[.54,.65],'rightAnkle':[.54,.80]};
  if(missing)points.remove('nose');
  return MetricPose(t,aspect,points);
}
MetricReport report(List<MetricPose> samples,{bool faceOn=true,bool right=true,Map<String,int> marks=const {'P1':0,'P4':160,'P7':320}})=>
  buildMetricReport(samples:samples,faceOn:faceOn,rightHanded:right,start:0,end:480,appliedMarks:marks);

void main(){
  test('projected movement uses aspect corrected fixed P1 torso length',(){
    final r=report([pose(0),pose(80,shift:.01),pose(160,shift:.02),pose(240,shift:-.01),pose(320,shift:.01)]);
    expect(r.frames[2].values[SwingMetric.headShift],closeTo(20,1e-9));
    expect(r.frames[1].values[SwingMetric.hipShift],closeTo(10,1e-9));
    expect(r.maxDisplacement(SwingMetric.headShift),closeTo(20,1e-9));
    expect(r.atPhase('P4')!.timeMs,160);
  });
  test('lead/trail angles follow handedness, and image projection is corrected',(){
    final right=report([pose(0)]),left=report([pose(0)],right:false);
    expect(right.frames.first.values[SwingMetric.leadElbow],closeTo(90,1e-8));
    expect(right.frames.first.values[SwingMetric.trailElbow],closeTo(180,1e-8));
    expect(left.frames.first.values[SwingMetric.leadElbow],closeTo(180,1e-8));
  });
  test('angles use image aspect ratio, not raw normalized x/y',(){
    final r=report([const MetricPose(0,2,{'leftShoulder':[.4,.3],'leftElbow':[.5,.4],'leftWrist':[.6,.3]})]);
    expect(r.frames.first.values[SwingMetric.leadElbow],closeTo(126.86989765,1e-7));
  });
  test('missing or out-of-range address and DTL suppress displacement',(){
    for(final r in [report([pose(0),pose(80)],marks:{}),report([pose(0),pose(80)],faceOn:false),report([pose(0),pose(80)],marks:{'P1':500})]){
      expect(r.frames.first.values.containsKey(SwingMetric.headShift),isFalse);
      expect(r.frames.first.values[SwingMetric.leadElbow],closeTo(90,1e-8));
    }
  });
  test('invalid aspect or missing landmarks are not guessed',(){
    final r=report([pose(0),pose(80,missing:true),pose(160,aspect:1),const MetricPose(240,null,{}),pose(320)]);
    expect(r.frames[1].values.containsKey(SwingMetric.headShift),isFalse);
    expect(r.frames[2].values.containsKey(SwingMetric.hipShift),isFalse);
    expect(r.frames[3].values,isEmpty);
    expect(r.maxDisplacement(SwingMetric.headShift),isNull);
  });
  test('phase alignment independent of total duration',(){
    const a=PhaseMarkers(0,600,800),b=PhaseMarkers(100,400,700);
    expect(a.progress(300),closeTo(.5,1e-8));
    expect(b.progress(250),closeTo(.5,1e-8));
    expect(a.progress(700),closeTo(1.5,1e-8));
    expect(b.progress(550),closeTo(1.5,1e-8));
    expect(a.progress(-1),isNull);
    expect(a.tempo,3);
    expect(PhaseMarkers.fromMarks({'P1':0,'P4':160,'P7':160},0,480),isNull);
    expect(PhaseMarkers.fromMarks({'P1':0,'P4':160,'P7':480},0,480),isNull);
  });
  test('no metric is substituted from far away or another missing point',(){
    expect(nearestSample([pose(0),pose(240)],100,(p)=>p.timeMs),isNull);
    final r=report([pose(0),pose(80,missing:true),pose(160),pose(240),pose(320)],marks:{'P1':0,'P4':80,'P7':320});
    expect(r.atPhase('P4')!.values[SwingMetric.headShift],isNull);
    expect(compatibleReports(r,report([pose(0)],faceOn:false)),isFalse);
    expect(compatibleReports(r,report([pose(0)],right:false)),isFalse);
  });
}
