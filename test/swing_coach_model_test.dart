import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_coach_model.dart';
import 'package:swing_lab/swing_coach_store.dart';
import 'package:swing_lab/swing_metrics.dart';

MetricReport report({bool faceOn=true,bool markers=true})=>MetricReport(faceOn,true,0,500,
  [
    const MetricFrame(0,{SwingMetric.headShift:0,SwingMetric.hipShift:0,SwingMetric.leadKnee:155}),
    const MetricFrame(80,{SwingMetric.headShift:5,SwingMetric.hipShift:10}),
    const MetricFrame(160,{SwingMetric.headShift:8,SwingMetric.hipShift:15,SwingMetric.leadElbow:140}),
    const MetricFrame(240,{SwingMetric.headShift:2,SwingMetric.hipShift:7}),
    const MetricFrame(320,{SwingMetric.headShift:-3,SwingMetric.hipShift:3}),
  ],markers?{'P1':0,'P4':160,'P7':320}:{},markers?const PhaseMarkers(0,160,320):null,faceOn?0:null);
CoachMeasurement m(String id,double value,{bool faceOn=true,bool right=true})=>CoachMeasurement(id,1,faceOn,right,value);
PracticeGoal goal(CoachFocus focus,{double target=10,double tolerance=0})=>PracticeGoal(id:'a',focus:focus,baseline:m('first',15),target:target,tolerance:tolerance,createdMs:2);

void main(){
  test('only measured and confirmed report data produces a suggestion value',(){
    CoachMeasurement? value(CoachFocus focus,MetricReport r)=>coachMeasurement(focus:focus,report:r,recordId:'a',recordedMs:1);
    expect(value(CoachFocus.head,report())!.value,8);
    expect(value(CoachFocus.hip,report())!.value,15);
    expect(value(CoachFocus.tempo,report())!.value,1);
    expect(value(CoachFocus.elbow,report())!.value,140);
    expect(value(CoachFocus.knee,report())!.value,155);
    expect(value(CoachFocus.tempo,report(markers:false)),isNull);
    expect(value(CoachFocus.head,report(faceOn:false)),isNull);
  });
  test('personal goals use user-entered bounds not diagnosis scores',(){
    final g=goal(CoachFocus.hip);
    expect(g.reached(9),isTrue);
    expect(g.reached(11),isFalse);
    expect(g.gap(15),5);
    final t=PracticeGoal(id:'t',focus:CoachFocus.tempo,baseline:m('first',2.7),target:3,tolerance:.2,createdMs:2);
    expect(t.reached(3.1),isTrue);
    expect(t.reached(2.7),isFalse);
    expect(t.reached(3.4),isFalse);
    expect(PracticeGoal.isValidTarget(CoachFocus.tempo,3,0),isFalse);
    expect(PracticeGoal.isValidTarget(CoachFocus.elbow,181,2),isFalse);
    expect(PracticeGoal.isValidTarget(CoachFocus.hip,double.nan,0),isFalse);
  });
  test('require comparable cameras, settings and distinct recordings',(){
    final g=goal(CoachFocus.head);
    expect(g.canLog(m('first',7),sameSetup:true),isFalse);
    expect(g.canLog(m('next',7,right:false),sameSetup:true),isFalse);
    expect(g.canLog(m('next',7,faceOn:false),sameSetup:true),isFalse);
    expect(g.canLog(m('next',7),sameSetup:false),isFalse);
    final next=g.add(PracticeEntry(m('next',7),3,true),sameSetup:true);
    expect(next.entries.length,1);
    expect(next.canLog(m('next',6),sameSetup:true),isFalse);
    expect(g.entries,isEmpty);
  });
  test('goal storage round trips and retains practice completion',()async{
    final dir=await Directory.systemTemp.createTemp('coach_test_');
    try{
      final store=CoachStore(dir);
      expect(await store.load(),isEmpty);
      final g=goal(CoachFocus.hip).add(PracticeEntry(m('next',8),5,true),sameSetup:true);
      await store.save([g]);
      final restored=(await store.load()).single;
      expect(restored.toJson(),g.toJson());
      expect(restored.reached(restored.entries.single.measurement.value),isTrue);
      expect(restored.entries.single.practiced,isTrue);
      await store.save([]);
      expect(await store.load(),isEmpty);
    }finally{await dir.delete(recursive:true);}
  });
}
