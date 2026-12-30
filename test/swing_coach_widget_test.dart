import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_coach.dart';
import 'package:swing_lab/swing_coach_model.dart';
import 'package:swing_lab/swing_coach_store.dart';
import 'package:swing_lab/swing_store.dart';

class MemoryCoachStore extends CoachStore{
  List<PracticeGoal> items=[];
  MemoryCoachStore():super(Directory.systemTemp);
  @override Future<List<PracticeGoal>> load()async=>List.of(items);
  @override Future<void> save(List<PracticeGoal> goals)async{items=List.of(goals);}
}
SwingRecord sample(String id){
  return SwingRecord(id:id,name:'$id.mp4',filename:'$id.mp4',createdMs:100,durationMs:600,
    phases:{'P1':0,'P4':160,'P7':320},
    sequence:{'version':1,'start':0,'end':400,'faceOn':true,'rightHanded':true,'candidates':{},'reason':'test','samples':[
      for(var i=0;i<5;i++){'timeMs':i*80,'aspect':2.0,'wristHeight':.1,'points':{
        'nose':[.5+i*.01,.2],'leftShoulder':[.45,.3],'rightShoulder':[.55,.3],'leftHip':[.45,.5],'rightHip':[.55,.5],
        'leftElbow':[.4,.3],'leftWrist':[.4,.4],
      }}
    ]});
}
void main(){
  void viewport(WidgetTester t){
    t.view.physicalSize=const Size(800,1600);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
  }
  testWidgets('no analysis shows education but does not offer a goal',(tester)async{
    viewport(tester);
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:SwingCoachPage(store:SwingStore(),storage:MemoryCoachStore())));
    await tester.pumpAndSettle();
    expect(find.text('Quad-Y 코치'),findsOneWidget);
    expect(find.text('측정값 없음'),findsOneWidget);
    expect(find.text('Quad-Y 레슨 영상 보기'),findsOneWidget);
    expect(find.text('개인 목표 저장'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('personal goal is entered and stored without external service',(tester)async{
    viewport(tester);
    final storage=MemoryCoachStore(), store=SwingStore();
    store.records.add(sample('a'));
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:SwingCoachPage(store:store,storage:storage)));
    await tester.pumpAndSettle();
    expect(find.text('40.0%'),findsOneWidget);
    await tester.ensureVisible(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first,'30');
    await tester.ensureVisible(find.text('개인 목표 저장'));
    await tester.tap(find.text('개인 목표 저장'));
    await tester.pumpAndSettle();
    expect(storage.items.length,1);
    expect(storage.items.single.target,30);
    expect(storage.items.single.focus,CoachFocus.head);
    expect(find.text('30.0% 이하'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
