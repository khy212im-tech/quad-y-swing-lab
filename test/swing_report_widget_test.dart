import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_report.dart';
import 'package:swing_lab/swing_store.dart';

SwingRecord demo(String id,{bool faceOn=true}){
  final samples=<Map<String,dynamic>>[];
  for(var i=0;i<5;i++){
    samples.add({'timeMs':i*80,'aspect':2.0,'wristHeight':.1,'points':{
      'nose':[.5+i*.01,.2],'leftShoulder':[.45,.3],'rightShoulder':[.55,.3],
      'leftHip':[.45,.5],'rightHip':[.55,.5],
      'leftElbow':[.4,.3],'leftWrist':[.4,.4]
    }});
  }
  return SwingRecord(id:id,name:'$id.mp4',filename:'$id.mp4',createdMs:0,durationMs:600,
    phases:{'P1':0,'P4':160,'P7':320},sequence:{'version':1,'start':0,'end':400,'faceOn':faceOn,'rightHanded':true,'samples':samples,'candidates':{},'reason':'test'});
}
void main(){
  testWidgets('report uses saved samples and opens without media decoding',(tester)async{
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:SwingReportPage(record:demo('A'))));
    expect(find.text('스윙 분석 리포트'),findsOneWidget);
    expect(find.text('머리 최대 이동'),findsOneWidget);
    expect(find.text('40.0%'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('comparison asks user to confirm camera setup',(tester)async{
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:SwingReportPage(record:demo('A'),reference:demo('B'))));
    expect(find.text('스윙 데이터 비교'),findsOneWidget);
    final check=find.byType(CheckboxListTile);
    expect(check,findsOneWidget);
    expect(tester.widget<CheckboxListTile>(check).value,isFalse);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(check).value,isTrue);
    expect(tester.takeException(),isNull);
  });
  testWidgets('incompatible views do not allow comparison',(tester)async{
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:SwingReportPage(record:demo('A'),reference:demo('B',faceOn:false))));
    expect(find.byType(CheckboxListTile),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
