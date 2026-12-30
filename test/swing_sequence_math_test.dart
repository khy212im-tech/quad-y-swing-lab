import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_sequence_math.dart';

List<WristSample> signal(List<double?> heights) =>
  [for(var i=0;i<heights.length;i++) WristSample(i*80,heights[i])];

void main(){
  test('bounded timestamp sampling excludes end',(){
    expect(sampleTimes(100,400),[100,180,260,340]);
    expect(sampleTimes(0,8000).length,100);
    expect(sampleTimes(0,99999).length,100);
    expect(sampleTimes(5,5),isEmpty);
  });
  test('stable address, backswing peak and return produce ordered candidates',(){
    final result=estimateCandidates(signal([0,0,.02,0,.1,.26,.48,.72,1,1.12,.95,.55,.17,.1,.5,.9,1.2]));
    expect(result.phases.keys.toList(),['P1','P4','P7']);
    expect(result.phases['P1']!,lessThan(result.phases['P4']!));
    expect(result.phases['P4']!,lessThan(result.phases['P7']!));
    expect(result.phases['P7']!,lessThan(1200));
  });
  test('no motion and incomplete motion must abstain',(){
    expect(estimateCandidates(signal(List.filled(20,0))).phases,isEmpty);
    expect(estimateCandidates(signal([0,0,0,0,.1,.25,.4,.5,.6,.8,1,1.1,1.2,1.3])).phases,isEmpty);
  });
  test('low quality and unstable address must abstain',(){
    expect(estimateCandidates(signal([0,0,0,0,.1,.2,.4,null,null,null,null,null,null,null,null,.3,.2])).phases,isEmpty);
    expect(estimateCandidates(signal([0,.4,.7,.1,.4,.6,.7,.8,.9,1,.9,.5,.3,0,0])).phases,isEmpty);
  });
  test('duplicate time order must abstain',(){
    expect(estimateCandidates(List.generate(20,(_)=>const WristSample(0,1))).phases,isEmpty);
  });
}
