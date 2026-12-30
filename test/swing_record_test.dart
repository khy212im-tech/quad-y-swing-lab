import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_store.dart';

void main(){
  test('old records load without sequence analysis',(){
    final old=SwingRecord.fromJson({'id':'old','name':'old.mp4','filename':'old.mp4','createdMs':1,'durationMs':2500,'phases':{'P1':100},'guides':{}});
    expect(old.sequence,isEmpty);
    expect(old.phases['P1'],100);
  });
  test('sequence data round trips with manual marks',(){
    final record=SwingRecord(id:'id',name:'swing.mp4',filename:'id.mp4',createdMs:1,durationMs:6000,phases:{'P4':1000},sequence:{'version':1,'samples':[{'timeMs':80,'points':{'leftWrist':[.3,.4]}}]});
    final restored=SwingRecord.fromJson(record.toJson());
    expect(restored.sequence,record.sequence);
    expect(restored.phases,record.phases);
  });
}
