import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_trace_model.dart';
import 'package:swing_lab/swing_store.dart';

PixelFrame frame(List<(int,int)> centers,{int width=96,int height=72}) {
  final bytes=Uint8List(width*height*4);
  for(var i=0;i<bytes.length;i+=4){bytes[i]=22;bytes[i+1]=65;bytes[i+2]=29;bytes[i+3]=255;}
  for(final center in centers){
    for(var dy=-4;dy<=4;dy++){
      for(var dx=-4;dx<=4;dx++){
        if(dx*dx+dy*dy>16)continue;
        final i=((center.$2+dy)*width+center.$1+dx)*4;
        bytes[i]=230;bytes[i+1]=210;bytes[i+2]=180;
      }
    }
  }
  return PixelFrame(width,height,bytes);
}
void main(){
  test('matches isolated translated object locally',(){
    final base=frame([(25,35)]);
    final t=makeTraceTemplate(base,25/95,35/71,6)!;
    final result=matchTrace(TraceMatchRequest(frame([(39,27)]),t,25/95,35/71,24));
    expect(result.found,isTrue);
    expect(result.x,closeTo(39/95,.001));expect(result.y,closeTo(27/71,.001));
  });
  test('rejects two visually identical objects instead of hallucinating a path',(){
    final t=makeTraceTemplate(frame([(40,35)]),40/95,35/71,6)!;
    final match=matchTrace(TraceMatchRequest(frame([(30,35),(50,35)]),t,40/95,35/71,25));
    expect(match.found,isFalse);
    expect(match.reason,contains('여러 개'));
  });
  test('rejects absent object, flat seed, invalid coordinates and image dimension changes',(){
    final base=frame([(25,35)]);
    final t=makeTraceTemplate(base,25/95,35/71,6)!;
    expect(matchTrace(TraceMatchRequest(frame([]),t,25/95,35/71,24)).found,isFalse);
    expect(makeTraceTemplate(frame([]),25/95,35/71,6),isNull);
    expect(makeTraceTemplate(base,0,0,6),isNull);
    expect(makeTraceTemplate(base,double.nan,.5,6),isNull);
    expect(matchTrace(TraceMatchRequest(frame([],width:100),t,25/95,35/71,24)).found,isFalse);
  });
  test('rejects result at edge of prediction neighborhood',(){
    final t=makeTraceTemplate(frame([(25,35)]),25/95,35/71,6)!;
    final m=matchTrace(TraceMatchRequest(frame([(45,35)]),t,25/95,35/71,20));
    expect(m.found,isFalse);
  });
  test('manual correction replaces same time only, tracks separate and sorted',(){
    final trace=SwingTrace();
    trace.put(TraceTarget.club,const TracePoint(100,.2,.3,TraceOrigin.candidate));
    trace.put(TraceTarget.club,const TracePoint(50,.1,.2,TraceOrigin.manual));
    trace.put(TraceTarget.club,const TracePoint(100,.4,.5,TraceOrigin.manual));
    trace.put(TraceTarget.ball,const TracePoint(100,.9,.8,TraceOrigin.manual));
    expect(trace.points(TraceTarget.club).map((p)=>p.timeMs),[50,100]);
    expect(trace.at(TraceTarget.club,100)!.x,.4);
    expect(trace.at(TraceTarget.ball,100)!.x,.9);
    trace.clear(TraceTarget.club);expect(trace.points(TraceTarget.ball),hasLength(1));
  });
  test('missing points and long gaps are never connected',(){
    const a=TracePoint(10,.1,.2,TraceOrigin.manual),b=TracePoint(60,.2,.3,TraceOrigin.candidate),c=TracePoint(300,.3,.4,TraceOrigin.manual);
    expect(canConnect(a,b),isTrue);expect(canConnect(b,c),isFalse);
    expect(canConnect(a,TracePoint.missing(30)),isFalse);expect(canConnect(b,a),isFalse);
  });
  test('bounded sampling does not include existing marker time or video end',(){
    expect(traceTimes(0,101,50),[50,100]);expect(traceTimes(0,100,50),[50]);
    expect(traceTimes(500,5000,33,limit:3),[533,566,599]);expect(traceTimes(0,100,0),isEmpty);
  });
  test('trace and existing analyses round trip; old record remains valid',(){
    final record=SwingRecord(id:'x',name:'x.mp4',filename:'x.mp4',createdMs:0,durationMs:1000,phases:{'P1':50},guides:{'vertical':true},sequence:{'version':1});
    expect(record.trace,isEmpty);
    final trace=SwingTrace();trace.put(TraceTarget.club,const TracePoint(100,.2,.3,TraceOrigin.manual));trace.put(TraceTarget.ball,TracePoint.missing(200));
    record.trace.addAll(trace.toJson());
    final restored=SwingRecord.fromJson(record.toJson());
    final decoded=SwingTrace.fromJson(restored.trace,restored.durationMs);
    expect(decoded.toJson(),trace.toJson());expect(restored.phases,record.phases);expect(restored.guides,record.guides);expect(restored.sequence,record.sequence);
  });
  test('bad data and out-of-range sample times skipped',(){
    final trace=SwingTrace.fromJson({'version':1,'club':[{'timeMs':9,'origin':'manual','x':.3,'y':.5},{'timeMs':11,'origin':'manual','x':2,'y':.5},{'timeMs':1000,'origin':'missing'}]},1000);
    expect(trace.points(TraceTarget.club),hasLength(1));
  });
  test('point limit still permits corrections',(){
    final trace=SwingTrace();
    for(var i=0;i<SwingTrace.maxPoints;i++){expect(trace.put(TraceTarget.ball,TracePoint.missing(i)),isTrue);}
    expect(trace.put(TraceTarget.ball,TracePoint.missing(SwingTrace.maxPoints)),isFalse);
    expect(trace.put(TraceTarget.ball,const TracePoint(2,.2,.3,TraceOrigin.manual)),isTrue);
  });
}
