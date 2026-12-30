import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'swing_coach_model.dart';
import 'swing_coach_store.dart';
import 'swing_metrics.dart';
import 'swing_report.dart';
import 'swing_store.dart';

const _accent=Color(0xffb9f34d),_cyan=Color(0xff70d9ee),_muted=Color(0xffa7b3bb),_panel=Color(0xff171e24);
Widget _card(Widget child)=>Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:_panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xff2e3943))),child:Material(type:MaterialType.transparency,child:child));
Widget _hint(String s)=>Text(s,style:const TextStyle(color:_muted,fontSize:12,height:1.5));
Widget _heading(String s)=>Padding(padding:const EdgeInsets.only(top:22,bottom:10),child:Text(s,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800)));
String _date(int ms){
  final d=DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  return '${d.year}.${d.month.toString().padLeft(2,'0')}.${d.day.toString().padLeft(2,'0')}';
}
String _delta(double value,CoachFocus focus)=>'${value>0?'+':''}${focus.format(value)}';

class SwingCoachPage extends StatefulWidget{
  final SwingStore store;
  final SwingRecord? initialRecord;
  final CoachStore? storage;
  const SwingCoachPage({super.key,required this.store,this.initialRecord,this.storage});
  @override State<SwingCoachPage> createState()=>_SwingCoachPageState();
}
class _SwingCoachPageState extends State<SwingCoachPage>{
  late final CoachStore local;
  final reports=<String,MetricReport>{};
  final target=TextEditingController(),tolerance=TextEditingController();
  List<PracticeGoal> goals=[];
  CoachFocus focus=CoachFocus.head;
  String? recordId,goalId,error;
  bool loading=true,saving=false,creating=false,sameSetup=false,practiced=false;
  @override void initState(){
    super.initState();
    local=widget.storage??CoachStore(widget.store.directory);
    for(final r in widget.store.records){
      final data=reportForRecord(r);
      if(data!=null&&data.frames.isNotEmpty)reports[r.id]=data;
    }
    final initial=widget.initialRecord?.id;
    recordId=initial!=null&&reports.containsKey(initial)?initial:(reports.keys.isNotEmpty?reports.keys.first:null);
    if(_measurement(focus)==null&&_measurement(CoachFocus.tempo)!=null)focus=CoachFocus.tempo;
    _load();
  }
  @override void dispose(){target.dispose();tolerance.dispose();super.dispose();}
  SwingRecord? get record=>recordId==null?null:widget.store.records.where((r)=>r.id==recordId).firstOrNull;
  CoachMeasurement? _measurement(CoachFocus key){
    final r=record;if(r==null)return null;final report=reports[r.id];if(report==null)return null;
    return coachMeasurement(focus:key,report:report,recordId:r.id,recordedMs:r.createdMs);
  }
  List<PracticeGoal> get options=>goals.where((g)=>g.focus==focus).toList().reversed.toList();
  PracticeGoal? get active{
    final matches=options;if(matches.isEmpty)return null;
    return matches.where((g)=>g.id==goalId).firstOrNull??matches.first;
  }
  Future<void> _load()async{
    try{
      final items=await local.load();
      if(mounted)setState((){goals=items;loading=false;});
    }catch(_){if(mounted)setState((){error='코칭 목표 기록을 읽지 못했습니다. 기존 파일은 덮어쓰지 않습니다.';loading=false;});}
  }
  void _notice(String text){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));}
  void _resetContext(){sameSetup=false;practiced=false;target.clear();tolerance.clear();}
  void _focus(CoachFocus key){setState((){focus=key;goalId=null;creating=false;_resetContext();});}
  Future<bool> _persist(List<PracticeGoal> updated)async{
    if(saving||error!=null)return false;
    setState(()=>saving=true);
    try{await local.save(updated);if(!mounted)return false;setState(()=>goals=updated);return true;}
    catch(_){_notice('연습 목표를 저장하지 못했습니다. 기존 기록은 유지됩니다.');return false;}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> _createGoal(CoachMeasurement measure)async{
    final value=double.tryParse(target.text.trim());
    final range=focus.upperLimit?0.0:double.tryParse(tolerance.text.trim());
    if(value==null||range==null||!PracticeGoal.isValidTarget(focus,value,range)){
      _notice(focus.upperLimit?'0 이상의 유효한 개인 목표를 입력하세요.':'유효한 목표 및 0보다 큰 허용 오차를 입력하세요.');return;
    }
    final now=DateTime.now();
    final next=PracticeGoal(id:'goal_${now.microsecondsSinceEpoch}',focus:focus,baseline:measure,target:value,tolerance:range,createdMs:now.millisecondsSinceEpoch);
    if(await _persist([...goals,next])&&mounted){
      setState((){goalId=next.id;creating=false;_resetContext();});
      _notice('개인 연습 목표를 만들었습니다.');
    }
  }
  Future<void> _log(PracticeGoal goal,CoachMeasurement measurement)async{
    if(!goal.canLog(measurement,sameSetup:sameSetup))return;
    final updated=goal.add(PracticeEntry(measurement,DateTime.now().millisecondsSinceEpoch,practiced),sameSetup:sameSetup);
    if(await _persist(goals.map((g)=>g.id==updated.id?updated:g).toList())&&mounted){
      setState(()=>practiced=false);_notice('연습 결과를 저장했습니다.');
    }
  }
  Future<void> _delete(PracticeGoal goal)async{
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('목표와 연습 기록 삭제'),
      content:const Text('현재 목표 및 기록된 측정값만 삭제합니다. 원본 스윙 영상은 그대로 유지됩니다.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('삭제'))]));
    if(yes!=true||!mounted)return;
    if(await _persist(goals.where((g)=>g.id!=goal.id).toList())&&mounted){setState((){goalId=null;_resetContext();});_notice('목표를 삭제했습니다.');}
  }
  Future<void> _open(String link)async{
    final uri=Uri.parse(link);
    if(uri.scheme!='https'||!['youtu.be','www.youtube.com','quad-y-golf-note.pages.dev'].contains(uri.host))return;
    try{
      if(await launchUrl(uri,mode:LaunchMode.externalApplication))return;
    }catch(_){}
    if(!mounted)return;
    final copy=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('레슨 링크'),content:SelectableText(link),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('닫기')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('링크 복사'))]));
    if(copy==true){await Clipboard.setData(ClipboardData(text:link));_notice('링크를 복사했습니다.');}
  }
  Widget _lesson(CoachLesson lesson)=>_card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:44,height:44,decoration:BoxDecoration(color:const Color(0xff263b2d),borderRadius:BorderRadius.circular(12)),child:const Icon(Icons.play_circle_fill,color:_accent,size:28)),
      const SizedBox(width:10),Expanded(child:Text(lesson.title,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16))),
    ]),
    const SizedBox(height:10),_hint(lesson.description),
    const SizedBox(height:12),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:()=>_open(lesson.url),icon:const Icon(Icons.play_arrow),label:const Text('Quad-Y 레슨 영상 보기'))),
    const SizedBox(height:6),const Text('연습 체크리스트',style:TextStyle(fontWeight:FontWeight.bold)),
    for(var i=0;i<lesson.drill.length;i++)Padding(padding:const EdgeInsets.only(top:10),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:24,height:24,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xff263b2d),borderRadius:BorderRadius.circular(8)),child:Text('${i+1}',style:const TextStyle(color:_accent,fontSize:12,fontWeight:FontWeight.bold))),
      const SizedBox(width:8),Expanded(child:Text(lesson.drill[i],style:const TextStyle(fontSize:13,height:1.45))),
    ])),
    const SizedBox(height:10),_hint('연습 중 통증이나 불편함이 있으면 무리하지 마세요. 영상 링크는 외부 앱에서 열리며 스윙 데이터는 전송하지 않습니다.'),
  ]));
  Widget _measureCard(CoachMeasurement? m)=>_card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(focus.label,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w800)),
    const SizedBox(height:5),
    if(m==null)...[const Text('측정값 없음',style:TextStyle(color:_muted,fontSize:24,fontWeight:FontWeight.w900)),_hint(focus.upperLimit?'정면 영상의 AI 연속 분석 및 P1/P4/P7 확인과 유효 관절 데이터가 필요합니다.':'AI 연속 분석 및 실제 P1/P4/P7 마커를 확인하세요. 해당 관절이 가려지면 측정되지 않습니다.')]
    else ...[Text(focus.format(m.value),style:const TextStyle(color:_accent,fontSize:32,fontWeight:FontWeight.w900)),_hint('${m.faceOn?'정면':'측면'} · ${m.rightHanded?'오른손':'왼손'} · ${_date(m.recordedMs)}')],
    const SizedBox(height:5),_hint(focus.definition),const SizedBox(height:6),_hint('현재 영상에서 계산한 관찰값입니다. 정상/비정상 점수 또는 자동 진단이 아닙니다.'),
  ]));
  Widget _createPanel(CoachMeasurement m)=>_card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('현재 영상으로 새 목표 만들기',style:TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
    const SizedBox(height:5),_hint('기준 측정값 ${focus.format(m.value)} · 본인이 원하는 연습 목표를 입력하세요.'),
    const SizedBox(height:12),
    TextField(controller:target,enabled:!saving,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(border:const OutlineInputBorder(),labelText:focus.upperLimit?'허용 최대 이동량 (%)':'개인 목표 (${focus.unit})')),
    if(!focus.upperLimit)...[const SizedBox(height:10),TextField(controller:tolerance,enabled:!saving,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(border:const OutlineInputBorder(),labelText:'허용 오차 (${focus.unit})'))],
    const SizedBox(height:10),
    _hint(focus.upperLimit?'목표 이하에 도달하는지 확인합니다. 작은 수치가 항상 더 좋은 스윙을 의미하지 않습니다.':'개인 목표 ± 허용 오차 범위를 사용합니다. 일반적인 정답 각도나 비율을 지정하지 않습니다.'),
    const SizedBox(height:10),SizedBox(width:double.infinity,child:FilledButton(onPressed:saving?null:()=>_createGoal(m),child:Text(saving?'저장 중…':'개인 목표 저장'))),
    if(creating&&active!=null)TextButton(onPressed:saving?null:()=>setState(()=>creating=false),child:const Text('취소')),
  ]));
  Widget _goalPanel(PracticeGoal goal,CoachMeasurement? m){
    final matched=m!=null&&goal.baseline.sameView(m);
    final sameRecord=m?.recordId==goal.baseline.recordId;
    final existing=m!=null&&goal.entries.any((e)=>e.measurement.recordId==m.recordId);
    final confirmed=matched&&(sameSetup||sameRecord||existing);
    return _card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('나의 목표',style:TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
        const SizedBox(height:4),Text(goal.targetText,style:const TextStyle(color:_accent,fontWeight:FontWeight.w900,fontSize:24)),
      ])),IconButton(onPressed:saving?null:()=>_delete(goal),tooltip:'목표 삭제',icon:const Icon(Icons.delete_outline))]),
      const SizedBox(height:8),_hint('기준 ${focus.format(goal.baseline.value)} · ${_date(goal.baseline.recordedMs)} · ${goal.baseline.faceOn?'정면':'측면'} · ${goal.baseline.rightHanded?'오른손':'왼손'}'),
      if(m==null)_hint('측정값이 있는 새 스윙 영상을 선택하세요.')
      else if(!matched)_hint('기준 영상과 촬영 방향 또는 잡이 설정이 달라 비교할 수 없습니다.')
      else if(sameRecord)_hint('현재 영상은 목표의 기준 영상입니다. 연습 후 새 영상으로 결과를 기록하세요.')
      else if(existing)_hint('이 영상은 이미 현재 목표의 연습 기록에 포함되어 있습니다.')
      else CheckboxListTile(value:sameSetup,contentPadding:EdgeInsets.zero,onChanged:saving?null:(v)=>setState(()=>sameSetup=v==true),
        title:const Text('기준 영상과 같은 카메라 위치·배율·방향, 비슷한 클럽과 스윙 크기입니다.',style:TextStyle(fontSize:12)),controlAffinity:ListTileControlAffinity.leading),
      if(confirmed&&m!=null)...[
        const Divider(),
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[_hint('선택 영상'),Text(focus.format(m.value),style:const TextStyle(color:_cyan,fontSize:22,fontWeight:FontWeight.w800))])),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[_hint('기준 대비 변화'),Text(_delta(m.value-goal.baseline.value,focus),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800))])),
        ]),
        const SizedBox(height:10),
        Text(goal.reached(m.value)?'개인 목표 범위 도달':'개인 목표까지 ${focus.format(goal.gap(m.value))}',style:TextStyle(color:goal.reached(m.value)?_accent:_muted,fontWeight:FontWeight.w800)),
        _hint('입력한 개인 목표와의 차이입니다. 스윙 전체의 품질을 평가한 결과는 아닙니다.'),
      ],
      if(m!=null&&goal.canLog(m,sameSetup:sameSetup))...[
        CheckboxListTile(value:practiced,contentPadding:EdgeInsets.zero,onChanged:saving?null:(v)=>setState(()=>practiced=v==true),title:const Text('레슨의 연습을 진행했습니다.',style:TextStyle(fontSize:13)),controlAffinity:ListTileControlAffinity.leading),
        SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:saving?null:()=>_log(goal,m),icon:const Icon(Icons.save_outlined),label:const Text('새 스윙 결과 저장'))),
      ],
      TextButton(onPressed:saving||m==null?null:()=>setState((){creating=true;target.clear();tolerance.clear();}),child:const Text('별도의 새 목표 만들기')),
    ]));
  }
  Widget _history(PracticeGoal goal)=>_card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('비교 기록 ${goal.entries.length}회',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
    const SizedBox(height:8),
    if(goal.entries.isNotEmpty)...[
      SizedBox(height:160,width:double.infinity,child:CustomPaint(painter:_PracticePlot(goal))),
      _hint('그래프는 기준 영상과 저장한 순서의 측정값입니다. 목표선은 사용자가 설정한 값입니다.'),
      const SizedBox(height:8),
    ]else _hint('새로운 스윙 영상을 비교하고 결과를 저장하면 변화 그래프가 표시됩니다.'),
    Row(children:[Expanded(child:_hint('기준 · ${_date(goal.baseline.recordedMs)}')),Text(focus.format(goal.baseline.value),style:const TextStyle(fontWeight:FontWeight.w800))]),
    for(final e in goal.entries.reversed)...[
      const Divider(),Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_date(e.measurement.recordedMs)),_hint(e.practiced?'연습 완료 표시':'영상 비교 기록')])),Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
        Text(focus.format(e.measurement.value),style:const TextStyle(fontWeight:FontWeight.w900)),
        Text(goal.reached(e.measurement.value)?'개인 목표 범위':'범위 밖',style:TextStyle(fontSize:11,color:goal.reached(e.measurement.value)?_accent:_muted)),
      ])]),
    ],
    const SizedBox(height:8),_hint('이 기록은 기기에 저장한 목표 및 측정값입니다. 원본 영상을 삭제해도 목표 기록은 남으며, 목표 삭제로 함께 지울 수 있습니다.'),
  ]));
  @override Widget build(BuildContext context){
    final lesson=coachLessons[focus]!,measurement=_measurement(focus),goal=active;
    return Scaffold(appBar:AppBar(title:const Text('Quad-Y 코치')),
      body:SafeArea(child:loading?const Center(child:CircularProgressIndicator()):
      error!=null?Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(error!))):
      ListView(padding:const EdgeInsets.all(16),children:[
        const Text('내 연습의 기준을 만들어요',style:TextStyle(fontSize:24,fontWeight:FontWeight.w900)),
        const SizedBox(height:5),_hint('AI 관절 분석값과 내가 정한 목표에 맞춰 레슨을 참고하고, 새 스윙으로 변화를 확인하세요.'),
        _heading('분석 영상 선택'),
        _card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(reports.isEmpty)_hint('분석 기록이 아직 없습니다. 스윙 영상을 불러오고 AI 연속 분석을 실행하면 맞춤 측정값을 표시합니다.')
          else DropdownButton<String>(isExpanded:true,value:recordId,onChanged:saving?null:(v)=>setState((){recordId=v;sameSetup=false;practiced=false;}),
            items:widget.store.records.where((r)=>reports.containsKey(r.id)).map((r)=>DropdownMenuItem(value:r.id,child:Text('${_date(r.createdMs)} · ${r.name}',overflow:TextOverflow.ellipsis,maxLines:1))).toList()),
          const SizedBox(height:8),Wrap(spacing:6,runSpacing:5,children:[for(final key in CoachFocus.values)ChoiceChip(label:Text(key.label,style:const TextStyle(fontSize:12)),selected:focus==key,onSelected:saving?null:(_)=>_focus(key))]),
        ])),
        _heading('현재 측정'),_measureCard(measurement),
        _heading('추천 레슨'),_lesson(lesson),
        _heading('개인 연습 목표'),
        if(options.length>1&&!creating)_card(DropdownButton<String>(isExpanded:true,value:goal?.id,onChanged:saving?null:(v)=>setState((){goalId=v;sameSetup=false;practiced=false;}),
          items:options.map((g)=>DropdownMenuItem(value:g.id,child:Text('${_date(g.createdMs)} · ${g.targetText}',overflow:TextOverflow.ellipsis))).toList())),
        if((goal==null||creating)&&measurement!=null)_createPanel(measurement)
        else if(goal!=null)_goalPanel(goal,measurement)
        else _card(_hint('현재 영상의 측정값을 확보한 뒤 개인적인 목표를 정할 수 있습니다.')),
        if(goal!=null)...[_heading('연습 변화 기록'),_history(goal)],
        const SizedBox(height:16),
        OutlinedButton.icon(onPressed:()=>_open('https://quad-y-golf-note.pages.dev/content.html'),icon:const Icon(Icons.open_in_new),label:const Text('Quad-Y 전체 레슨 콘텐츠')),
        const SizedBox(height:6),_hint('이 코칭은 선택한 측정 항목과 규칙 기반 개인 목표에 연동됩니다. 생성형 AI 진단, 실제 3D 회전각, 발 압력, 체중 분포, 클럽이나 공의 움직임 측정은 제공하지 않습니다.'),
      ])));
  }
}
class _PracticePlot extends CustomPainter{
  final PracticeGoal goal;
  _PracticePlot(this.goal);
  @override void paint(Canvas canvas,Size size){
    final data=[goal.baseline.value,...goal.entries.map((e)=>e.measurement.value)];
    const left=42.0,right=8.0,top=12.0,bottom=22.0;
    final w=size.width-left-right,h=size.height-top-bottom;
    if(w<=0||h<=0)return;
    final range=[...data,goal.target,if(!goal.focus.upperLimit)goal.target-goal.tolerance,if(!goal.focus.upperLimit)goal.target+goal.tolerance];
    final low=range.reduce((a,b)=>math.min(a,b)),high=range.reduce((a,b)=>math.max(a,b));
    final margin=math.max(.1,(high-low)*.15);
    final min=math.max(0.0,low-margin),max=high+margin;
    if(max<=min)return;
    double x(int i)=>left+i*w/math.max(1,data.length-1);
    double y(double v)=>top+h*(max-v)/(max-min);
    final grid=Paint()..color=const Color(0xff344048)..strokeWidth=1;
    void label(String s,double xx,double yy){
      final t=TextPainter(text:TextSpan(text:s,style:const TextStyle(fontSize:10,color:_muted)),textDirection:TextDirection.ltr)..layout();
      t.paint(canvas,Offset(xx.clamp(0.0,math.max(0.0,size.width-t.width)).toDouble(),yy));
    }
    for(var i=0;i<=3;i++){final v=max-(max-min)*i/3,yy=y(v);canvas.drawLine(Offset(left,yy),Offset(left+w,yy),grid);label(v.toStringAsFixed(goal.focus==CoachFocus.tempo?1:0),0,yy-6);}
    if(!goal.focus.upperLimit){
      final upper=y(goal.target+goal.tolerance).clamp(top,top+h).toDouble(),lower=y(goal.target-goal.tolerance).clamp(top,top+h).toDouble();
      canvas.drawRect(Rect.fromLTRB(left,upper,left+w,lower),Paint()..color=_accent.withValues(alpha:.13));
    }
    canvas.drawLine(Offset(left,y(goal.target)),Offset(left+w,y(goal.target)),Paint()..color=_accent..strokeWidth=1.3);
    final p=Paint()..color=_cyan..strokeWidth=2.5;
    for(var i=0;i<data.length;i++){
      if(i>0)canvas.drawLine(Offset(x(i-1),y(data[i-1])),Offset(x(i),y(data[i])),p);
      canvas.drawCircle(Offset(x(i),y(data[i])),3.2,p);
    }
    label('기준',left-6,top+h+4);label('최근',left+w-22,top+h+4);
  }
  @override bool shouldRepaint(covariant _PracticePlot old)=>old.goal!=goal;
}
