import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'swing_store.dart';
import 'swing_math.dart';
import 'pose_analysis.dart';
import 'swing_sequence.dart';
import 'swing_report.dart';
import 'swing_coach.dart';
import 'swing_trace.dart';
import 'swing_capture.dart';

const bg=Color(0xff0e1216),panel=Color(0xff171e24),outline=Color(0xff2e3943),muted=Color(0xffa7b3bb),accent=Color(0xffb9f34d),ink=Color(0xff152007),cyan=Color(0xff70d9ee);
const phases=['어드레스','테이크어웨이','백스윙 중간','탑','전환','다운스윙','임팩트','팔로스루'];
String timeText(int ms){final v=math.max(0,ms);return '${v~/60000}:${(v~/1000%60).toString().padLeft(2,'0')}.${(v~/10%100).toString().padLeft(2,'0')}';}
Widget section(String t)=>Padding(padding:const EdgeInsets.only(top:24,bottom:10),child:Text(t,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800)));
Widget hint(String t)=>Padding(padding:const EdgeInsets.only(top:8),child:Text(t,style:const TextStyle(color:muted,fontSize:12,height:1.45)));
Widget box(Widget child,{Color color=panel,EdgeInsets padding=const EdgeInsets.all(15)})=>Container(padding:padding,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(18),border:Border.all(color:outline)),child:Material(type:MaterialType.transparency,child:child));
Widget button(String name,VoidCallback? onPressed,{bool primary=false,IconData? icon})=>FilledButton.tonalIcon(onPressed:onPressed,style:FilledButton.styleFrom(backgroundColor:primary?accent:const Color(0xff253036),foregroundColor:primary?ink:Colors.white,padding:const EdgeInsets.symmetric(horizontal:12,vertical:12),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),icon:icon==null?const SizedBox.shrink():Icon(icon,size:18),label:Text(name,textAlign:TextAlign.center,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w700)));
Widget empty(String t,String desc)=>box(Column(children:[const Icon(Icons.video_library_outlined,size:36,color:muted),const SizedBox(height:10),Text(t,style:const TextStyle(fontWeight:FontWeight.bold)),hint(desc)]));

void main(){WidgetsFlutterBinding.ensureInitialized();runApp(const StudioApp());}
class StudioApp extends StatelessWidget {
 const StudioApp({super.key});
 @override Widget build(BuildContext context)=>MaterialApp(title:'Quad-Y Swing Lab',debugShowCheckedModeBanner:false,theme:ThemeData(useMaterial3:true,brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:ColorScheme.fromSeed(seedColor:accent,brightness:Brightness.dark).copyWith(primary:accent,onPrimary:ink,surface:panel),fontFamily:'Roboto'),home:const Shell());
}
class Shell extends StatefulWidget{const Shell({super.key});@override State<Shell> createState()=>_ShellState();}
class _ShellState extends State<Shell>{
 final store=SwingStore();final picker=ImagePicker();int tab=0;SwingRecord? selected;bool ready=false,busy=false;String? error;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{try{await store.init();if(mounted)setState(()=>ready=true);if(Platform.isAndroid){final recovered=await picker.retrieveLostData();if(recovered.files?.isNotEmpty??false){await _accept(recovered.files!.first);}}}catch(e){if(mounted)setState(()=>error='기록 저장소 초기화 실패: $e');}}
 void message(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> pick(ImageSource source)async{if(!ready||busy)return;try{final file=await picker.pickVideo(source:source);if(file!=null)await _accept(file);}catch(e){message('영상을 가져오지 못했습니다: $e');}}
 Future<void> _accept(XFile file)async{if(!mounted)return;setState(()=>busy=true);try{final r=await store.add(file);if(mounted)setState((){selected=r;tab=1;});message('영상 저장 완료');}catch(e){message('영상 저장 실패: $e');}finally{if(mounted)setState(()=>busy=false);}}
 void open(SwingRecord r)=>setState((){selected=r;tab=1;});
 Future<void> change()async{try{await store.save();}catch(e){message('분석 기록 저장 실패');}}
 Future<void> remove(SwingRecord r)async{final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('영상 삭제'),content:const Text('앱 내부의 영상 사본과 분석 기록을 삭제합니다. 원본 갤러리에는 영향을 주지 않습니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('취소')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('삭제'))]));if(yes!=true)return;try{await store.remove(r);if(mounted)setState((){if(selected?.id==r.id)selected=null;});message('삭제 완료');}catch(e){message('영상 삭제 실패: $e');}}
 Widget recordTile(SwingRecord r,{bool deletable=false})=>ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:10),leading:Container(width:44,height:44,decoration:BoxDecoration(color:const Color(0xff273038),borderRadius:BorderRadius.circular(11)),child:const Icon(Icons.play_arrow,color:accent)),title:Text(r.name,maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text('${DateTime.fromMillisecondsSinceEpoch(r.createdMs).toLocal().toString().substring(0,10)} · ${timeText(r.durationMs)}',style:const TextStyle(fontSize:11,color:muted)),onTap:()=>open(r),trailing:deletable?IconButton(onPressed:()=>remove(r),icon:const Icon(Icons.delete_outline),color:Colors.redAccent):const Icon(Icons.chevron_right));
 Widget home()=>ListView(
   padding:const EdgeInsets.all(18),
   children:[
     box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       const Text('MY SWING LAB',style:TextStyle(color:accent,fontSize:11,letterSpacing:1.8,fontWeight:FontWeight.w800)),
       const SizedBox(height:9),
       const Text('내 스윙을\n기록하고 분석하세요.',style:TextStyle(fontSize:27,fontWeight:FontWeight.w900,height:1.25)),
       hint('영상을 기록하고 슬로모션, AI 관절 분석, 비교로 변화를 확인하세요.'),
       const SizedBox(height:14),
       Row(children:[
         Expanded(child:button('스윙 촬영',()=>pick(ImageSource.camera),primary:true,icon:Icons.videocam)),
         const SizedBox(width:8),
         Expanded(child:button('영상 가져오기',()=>pick(ImageSource.gallery),icon:Icons.video_library)),
       ]),
       const SizedBox(height:8),
       SizedBox(width:double.infinity,child:button('자동 스윙 촬영 (실험)',openCapture,primary:true,icon:Icons.motion_photos_auto)),
     ]),color:const Color(0xff1b2f2b)),
     section('내 연습 코치'),
     box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       const Text('Quad-Y 코치',style:TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
       hint('AI 측정값으로 개인 목표를 만들고, 3D 레슨과 연습 기록을 확인하세요.'),
       const SizedBox(height:10),
       SizedBox(width:double.infinity,child:button('코치 열기',openCoach,primary:true,icon:Icons.sports_golf)),
     ])),
     section('분석 도구'),
     GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:1.22,crossAxisSpacing:9,mainAxisSpacing:9,children:[
       tool(Icons.slow_motion_video,'프레임 분석','슬로모션 · 구간 마킹',1),
       tool(Icons.accessibility_new,'AI 자세 분석','연속 관절 추적 · 구간 후보',1),
       tool(Icons.track_changes,'클럽 · 볼 트레이서','영상 위 2D 궤적',1),
       tool(Icons.compare,'스윙 비교','두 영상 동시 재생',2),
       tool(Icons.folder_outlined,'스윙 기록','기기 내 영상 관리',3),
       tool(Icons.assessment_outlined,'데이터 리포트','구간별 기록 확인',1),
     ]),
     section('최근 스윙'),
     if(store.records.isEmpty)empty('첫 스윙을 기록하세요','촬영 또는 기존 영상을 가져오세요.')
     else for(final r in store.records.take(3))Padding(padding:const EdgeInsets.only(bottom:8),child:box(recordTile(r),padding:EdgeInsets.zero)),
     hint('AI 분석은 2D 관절 추정이며 스윙 오류의 자동 진단이나 실제 3D 회전각 측정은 포함되지 않습니다.'),
   ],
 );
 Future<void> openCapture()async{
   if(!ready||busy)return;
   final record=await Navigator.of(context).push<SwingRecord>(MaterialPageRoute(builder:(_)=>SwingCapturePage(store:store)));
   if(mounted&&record!=null){open(record);message('스윙 영상 저장 완료');}
 }
 Future<void> openCoach()async{
   if(!ready||busy)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingCoachPage(store:store)));
 }

 Widget tool(IconData i,String name,String desc,int dest)=>InkWell(borderRadius:BorderRadius.circular(18),onTap:()=>setState(()=>tab=dest),child:box(Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Icon(i,color:accent,size:29),const SizedBox(height:8),Text(name,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w800)),Text(desc,maxLines:2,style:const TextStyle(color:muted,fontSize:11))])));
 Widget library()=>ListView(padding:const EdgeInsets.all(18),children:[Row(children:[const Expanded(child:Text('스윙 기록',style:TextStyle(fontWeight:FontWeight.w800,fontSize:24))),button('+ 영상',()=>pick(ImageSource.gallery),primary:true)]),const SizedBox(height:12),if(store.records.isEmpty)empty('저장된 영상이 없어요','새 영상을 추가해 주세요.')else for(final r in store.records)Padding(padding:const EdgeInsets.only(bottom:8),child:box(recordTile(r,deletable:true),padding:EdgeInsets.zero)),hint('앱 내부 저장소의 영상 사본입니다. 앱을 삭제하면 기록도 삭제됩니다.')]);
 @override Widget build(BuildContext context){final Widget body;if(error!=null){body=Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(error!)));}else if(!ready){body=const Center(child:CircularProgressIndicator());}else if(tab==0){body=home();}else if(tab==1){body=selected==null?ListView(padding:const EdgeInsets.all(18),children:[const Text('스윙 분석',style:TextStyle(fontWeight:FontWeight.w800,fontSize:24)),const SizedBox(height:12),empty('분석할 영상 없음','아래에서 영상 선택 또는 가져오기를 이용하세요.'),const SizedBox(height:12),button('영상 가져오기',()=>pick(ImageSource.gallery),primary:true),for(final r in store.records)recordTile(r)]):AnalysisPage(key:ValueKey(selected!.id),record:selected!,video:store.file(selected!),changed:change,store:store);}else if(tab==2){body=ComparePage(store:store);}else{body=library();}
 return Scaffold(appBar:AppBar(backgroundColor:bg,title:Row(children:[Container(width:36,height:36,decoration:BoxDecoration(color:accent,borderRadius:BorderRadius.circular(10)),alignment:Alignment.center,child:const Text('QY',style:TextStyle(color:ink,fontWeight:FontWeight.w900))),const SizedBox(width:9),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Quad-Y',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900)),Text('SWING LAB',style:TextStyle(fontSize:10,color:muted,letterSpacing:1.5))])]),actions:const [Padding(padding:EdgeInsets.only(right:16),child:Text('0.8 BETA',style:TextStyle(color:accent,fontSize:11,fontWeight:FontWeight.w800)))]),body:Stack(children:[SafeArea(top:false,child:body),if(busy)const ColoredBox(color:Color(0xb0000000),child:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[CircularProgressIndicator(),SizedBox(height:14),Text('영상 저장 중…')])))]),bottomNavigationBar:NavigationBar(backgroundColor:panel,selectedIndex:tab,onDestinationSelected:busy?null:(i)=>setState(()=>tab=i),destinations:const [NavigationDestination(icon:Icon(Icons.home_outlined),label:'홈'),NavigationDestination(icon:Icon(Icons.analytics_outlined),label:'분석'),NavigationDestination(icon:Icon(Icons.compare),label:'비교'),NavigationDestination(icon:Icon(Icons.folder_outlined),label:'기록')]));}
}

class VideoSurface extends StatelessWidget{
 final VideoPlayerController player;final Widget? overlay;final double maxHeight;
 const VideoSurface({super.key,required this.player,this.overlay,this.maxHeight=400});
 @override Widget build(BuildContext context){if(!player.value.isInitialized)return const SizedBox(height:180,child:Center(child:CircularProgressIndicator()));return LayoutBuilder(builder:(c,cons){final ar=player.value.aspectRatio>0?player.value.aspectRatio:1.0;final height=math.min(maxHeight,cons.maxWidth/ar);final width=height*ar;return Container(color:Colors.black,height:height,alignment:Alignment.center,child:SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[VideoPlayer(player),if(overlay!=null)overlay!])));});}
}

class GuidePainter extends CustomPainter{
 final Map<String,dynamic> guides;final List<Offset> pending;
 GuidePainter(this.guides,this.pending);
 @override void paint(Canvas c,Size s){final paint=Paint()..strokeWidth=2..color=accent..strokeCap=StrokeCap.round;Offset from(Object? item){final list=item as List;return Offset((list[0] as num).toDouble()*s.width,(list[1] as num).toDouble()*s.height);}if(guides['vertical']==true)c.drawLine(Offset(s.width/2,0),Offset(s.width/2,s.height),paint);if(guides['horizontal']==true)c.drawLine(Offset(0,s.height/2),Offset(s.width,s.height/2),paint);
 for(final line in (guides['lines'] as List? ?? [])){if(line is List&&line.length==2){final a=from(line[0]),b=from(line[1]);c.drawLine(a,b,paint);c.drawCircle(a,3,paint);c.drawCircle(b,3,paint);}}
 paint.color=cyan;for(final angle in (guides['angles'] as List? ?? [])){if(angle is List&&angle.length==3){final a=from(angle[0]),b=from(angle[1]),d=from(angle[2]);c.drawLine(a,b,paint);c.drawLine(b,d,paint);for(final p in [a,b,d])c.drawCircle(p,3,paint);final n=interiorAngle(a.dx,a.dy,b.dx,b.dy,d.dx,d.dy);if(n!=null){final text=TextPainter(text:TextSpan(text:'${n.toStringAsFixed(1)}°',style:const TextStyle(color:cyan,fontSize:13,fontWeight:FontWeight.bold)),textDirection:TextDirection.ltr)..layout();text.paint(c,Offset((b.dx+4).clamp(0.0,math.max(0.0,s.width-text.width)).toDouble(),math.max(0.0,b.dy-text.height)));}}}
 for(var i=0;i<pending.length;i++){final p=Offset(pending[i].dx*s.width,pending[i].dy*s.height);c.drawCircle(p,4,paint);if(i>0)c.drawLine(Offset(pending[i-1].dx*s.width,pending[i-1].dy*s.height),p,paint);}}
 @override bool shouldRepaint(covariant GuidePainter old)=>true;
}
class AnalysisPage extends StatefulWidget{
 final SwingRecord record;final File video;final Future<void> Function() changed;final SwingStore store;
 const AnalysisPage({super.key,required this.record,required this.video,required this.changed,required this.store});
 @override State<AnalysisPage> createState()=>_AnalysisPageState();
}
class _AnalysisPageState extends State<AnalysisPage>{
 late final VideoPlayerController player;bool loading=true,posing=false;String? error;int fps=30;double speed=1;String drawing='';final List<Offset> pending=[];
 @override void initState(){super.initState();player=VideoPlayerController.file(widget.video);_init();}
 Future<void> _init()async{try{await player.initialize();if(!mounted)return;player.addListener(_update);setState(()=>loading=false);}catch(e){if(mounted)setState((){loading=false;error='영상 재생 실패: $e';});}}
 void _update(){if(mounted)setState((){});}
 @override void dispose(){player.removeListener(_update);player.dispose();super.dispose();}
 Map<String,dynamic> get guides=>widget.record.guides;Map<String,int> get marks=>widget.record.phases;
 void toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> seek(int ms)async{await player.pause();await player.seekTo(Duration(milliseconds:ms.clamp(0,player.value.duration.inMilliseconds).toInt()));}
 Future<void> shift(int delta)=>seek(player.value.position.inMilliseconds+delta);
 Future<void> play()async{if(player.value.isPlaying)await player.pause();else{if(player.value.position>=player.value.duration)await player.seekTo(Duration.zero);await player.play();}}
 Future<void> changeSpeed(double s)async{try{await player.setPlaybackSpeed(s);if(mounted)setState(()=>speed=s);}catch(_){toast('이 영상에서 해당 재생 속도를 적용할 수 없습니다.');}}
 void toggleGuide(String key){setState(()=>guides[key]=guides[key]!=true);unawaited(widget.changed());}
 void toggleDrawing(String mode){setState((){drawing=drawing==mode?'':mode;pending.clear();});}
 void tapGuide(TapUpDetails e,Size size){if(drawing.isEmpty||size.width==0||size.height==0)return;unawaited(player.pause());setState((){pending.add(Offset((e.localPosition.dx/size.width).clamp(0.0,1.0).toDouble(),(e.localPosition.dy/size.height).clamp(0.0,1.0).toDouble()));final n=drawing=='line'?2:3;if(pending.length==n){final key=n==2?'lines':'angles';final list=List<dynamic>.from(guides[key]??[]);list.add(pending.map((p)=>[p.dx,p.dy]).toList());guides[key]=list;pending.clear();unawaited(widget.changed());}});}
 void mark(int index){final k='P${index+1}';if(marks.containsKey(k)){unawaited(seek(marks[k]!));return;}setState(()=>marks[k]=player.value.position.inMilliseconds);unawaited(widget.changed());}
 Future<void> pose()async{if(posing)return;await player.pause();final time=player.value.position.inMilliseconds;if(!mounted)return;setState(()=>posing=true);try{final result=await analyzePose(widget.video,time);if(!mounted)return;await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,builder:(c)=>PoseSheet(result:result));}catch(e){toast('AI 분석 실패: 선택한 프레임 또는 기기에서 다시 시도하세요.');}finally{if(mounted)setState(()=>posing=false);}}
 Future<void> sequence()async{
   await player.pause();
   if(!mounted)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingSequencePage(video:widget.video,record:widget.record,initialMs:player.value.position.inMilliseconds,changed:widget.changed)));
   if(mounted)setState((){});
 }
 Future<void> trace()async{
   await player.pause();
   if(!mounted)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingTracePage(video:widget.video,record:widget.record,initialMs:player.value.position.inMilliseconds,save:widget.store.save)));
   if(mounted)setState((){});
 }
 Future<void> report()async{
   await player.pause();
   if(!mounted)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingReportPage(record:widget.record)));
 }
 Future<void> coach()async{
   await player.pause();
   if(!mounted)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingCoachPage(store:widget.store,initialRecord:widget.record)));
 }
 Widget chip(String text,bool enabled,VoidCallback f)=>ChoiceChip(label:Text(text,style:const TextStyle(fontSize:12)),selected:enabled,onSelected:(_)=>f(),selectedColor:const Color(0xff344726));
 @override Widget build(BuildContext context){if(loading)return const Center(child:CircularProgressIndicator());if(error!=null)return Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(error!)));final dur=player.value.duration.inMilliseconds;final pos=player.value.position.inMilliseconds.clamp(0,math.max(1,dur)).toDouble();final ratio=tempoRatio(marks['P1'],marks['P4'],marks['P7']);return ListView(padding:const EdgeInsets.all(18),children:[const Text('스윙 분석',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),Text(widget.record.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:12)),const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(16),child:VideoSurface(player:player,overlay:LayoutBuilder(builder:(c,k)=>GestureDetector(behavior:HitTestBehavior.opaque,onTapUp:drawing.isEmpty?null:(e)=>tapGuide(e,Size(k.maxWidth,k.maxHeight)),child:CustomPaint(painter:GuidePainter(guides,pending)))))),const SizedBox(height:9),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${timeText(pos.toInt())} / ${timeText(dur)}',style:const TextStyle(color:muted,fontWeight:FontWeight.w700,fontSize:12)),Slider(value:pos,max:math.max(1,dur).toDouble(),onChanged:(v)=>seek(v.round())),Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[IconButton(onPressed:()=>shift(-(1000/fps).round()),icon:const Icon(Icons.skip_previous)),TextButton(onPressed:()=>shift(-1000),child:const Text('−1s')),FilledButton(onPressed:play,style:FilledButton.styleFrom(backgroundColor:accent,foregroundColor:ink),child:Icon(player.value.isPlaying?Icons.pause:Icons.play_arrow)),TextButton(onPressed:()=>shift(1000),child:const Text('+1s')),IconButton(onPressed:()=>shift((1000/fps).round()),icon:const Icon(Icons.skip_next))]),hint('재생 속도'),Wrap(spacing:6,children:[for(final s in [.25,.5,.75,1.0,1.5])chip('${s}×',speed==s,()=>changeSpeed(s))]),hint('프레임 간격 기준 (FPS)'),Wrap(spacing:6,children:[for(final n in [30,60,120])chip('$n',fps==n,()=>setState(()=>fps=n))]),hint('원본 프레임 번호가 아닌 선택 FPS에 따른 시간 간격 이동입니다.')])),section('AI 연속 스윙 분석'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('스윙 전체 관절 추적',style:TextStyle(fontWeight:FontWeight.w800)),hint('1.2~8초 구간을 분석해 관절과 손목 움직임을 추적하고 정면 스윙 구간 후보를 검토합니다.'),const SizedBox(height:10),SizedBox(width:double.infinity,child:button(widget.record.sequence.isEmpty?'AI 연속 분석':'AI 분석 기록 / 다시 분석',posing?null:sequence,primary:true,icon:Icons.auto_awesome)),hint('임팩트는 손목 높이 복귀 후보입니다. 확인한 마커만 적용합니다.')])),section('클럽 · 볼 트레이서'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('영상 위 2D 궤적',style:TextStyle(fontWeight:FontWeight.w800)),hint('클럽 또는 공 중심을 직접 지정하고 반자동 이미지 추적 후보를 검토하세요.'),const SizedBox(height:10),SizedBox(width:double.infinity,child:button('궤적 추적 열기',trace,primary:true,icon:Icons.track_changes))])),section('스윙 분석 리포트'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('머리·골반 이동 / 관절 각도',style:TextStyle(fontWeight:FontWeight.w800)),hint('AI 연속 관절 데이터와 확인한 P1/P4/P7 마커를 사용해 움직임 그래프와 구간별 자세를 확인합니다.'),const SizedBox(height:10),SizedBox(width:double.infinity,child:button('분석 리포트 열기',widget.record.sequence.isEmpty?null:report,primary:true,icon:Icons.assessment_outlined)),if(widget.record.sequence.isEmpty)hint('먼저 AI 연속 분석을 실행하세요.'),const SizedBox(height:8),SizedBox(width:double.infinity,child:button('코치 / 개인 연습 목표',coach,icon:Icons.sports_golf))])),section('AI 자세 분석'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('현재 프레임 관절 감지',style:TextStyle(fontWeight:FontWeight.w800)),hint('감지된 관절 좌표와 팔꿈치·무릎의 2D 각도를 표시합니다.'),const SizedBox(height:10),SizedBox(width:double.infinity,child:button(posing?'AI 분석 중…':'현재 프레임 AI 분석',posing?null:pose,primary:true,icon:Icons.accessibility_new)),hint('신뢰도 기준에 미달하면 측정값을 표시하지 않습니다.')])),section('수동 자세 가이드'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Wrap(spacing:6,children:[chip('수직',guides['vertical']==true,()=>toggleGuide('vertical')),chip('수평',guides['horizontal']==true,()=>toggleGuide('horizontal')),chip('선 그리기',drawing=='line',()=>toggleDrawing('line')),chip('각도',drawing=='angle',()=>toggleDrawing('angle'))]),hint(drawing=='line'?'영상의 두 지점을 순서대로 터치하세요.':drawing=='angle'?'첫점·꼭짓점·끝점을 터치하세요.':'가이드 위치는 현재 영상 화면에 저장됩니다.'),button('가이드 초기화',()=>setState((){guides.clear();pending.clear();drawing='';unawaited(widget.changed());}))])),section('스윙 구간 마킹'),box(Column(children:[GridView.count(crossAxisCount:4,childAspectRatio:1.2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:5,mainAxisSpacing:6,children:[for(var i=0;i<8;i++)InkWell(onTap:()=>mark(i),onLongPress:()=>setState((){marks.remove('P${i+1}');unawaited(widget.changed());}),child:box(Column(mainAxisAlignment:MainAxisAlignment.center,children:[Text('P${i+1}',style:TextStyle(fontWeight:FontWeight.w900,color:marks.containsKey('P${i+1}')?accent:Colors.white)),Text(marks.containsKey('P${i+1}')?timeText(marks['P${i+1}']!):phases[i],maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:9))]),padding:const EdgeInsets.all(3),color:marks.containsKey('P${i+1}')?const Color(0xff304022):panel))]),hint('탭: 현재 위치 기록 또는 이동 · 길게 누르기: 삭제')])),section('스윙 템포'),box(Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('백스윙 : 다운스윙',style:TextStyle(fontWeight:FontWeight.w700)),hint(ratio==null?'P1 어드레스, P4 탑, P7 임팩트를 표시하세요.':'수동 구간 마킹 기반 측정')])),Text(ratio==null?'—':'${ratio.toStringAsFixed(1)}:1',style:const TextStyle(color:accent,fontWeight:FontWeight.w900,fontSize:27))]))]);}
}

class PoseSheet extends StatelessWidget{
 final PoseFrame result;const PoseSheet({super.key,required this.result});
 @override Widget build(BuildContext context){final values=<String,double?>{'왼쪽 팔꿈치':result.angle(PoseLandmarkType.leftShoulder,PoseLandmarkType.leftElbow,PoseLandmarkType.leftWrist),'오른쪽 팔꿈치':result.angle(PoseLandmarkType.rightShoulder,PoseLandmarkType.rightElbow,PoseLandmarkType.rightWrist),'왼쪽 무릎':result.angle(PoseLandmarkType.leftHip,PoseLandmarkType.leftKnee,PoseLandmarkType.leftAnkle),'오른쪽 무릎':result.angle(PoseLandmarkType.rightHip,PoseLandmarkType.rightKnee,PoseLandmarkType.rightAnkle),'어깨선 기울기':result.tilt(PoseLandmarkType.leftShoulder,PoseLandmarkType.rightShoulder),'골반선 기울기':result.tilt(PoseLandmarkType.leftHip,PoseLandmarkType.rightHip)};return SafeArea(child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.fromLTRB(20,0,20,20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('AI 자세 분석 결과',style:TextStyle(fontSize:22,fontWeight:FontWeight.w800)),hint('선택 시간 ${timeText(result.timeMs)} · 화면 내 신뢰도 기준 관절 ${result.count}/33'),const SizedBox(height:12),LayoutBuilder(builder:(c,k){final ratio=result.size.width/result.size.height;final h=math.min(290.0,k.maxWidth/ratio);return Center(child:SizedBox(width:h*ratio,height:h,child:Stack(fit:StackFit.expand,children:[Image.memory(result.jpeg,fit:BoxFit.fill),CustomPaint(painter:PosePainter(result))])));}),section('2D 투영각'),for(final v in values.entries)Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[Expanded(child:Text(v.key)),Text(v.value==null?'측정 불가':'${v.value!.toStringAsFixed(1)}°',style:TextStyle(color:v.value==null?muted:accent,fontWeight:FontWeight.bold))])),hint('프레임 추출은 지정 시간에 가까운 영상 이미지입니다. 0.50은 화면 내 관절 신뢰도의 개발 기준이며 골프 자세 정확도 보증이 아닙니다. 실제 3D 회전각 및 X-Factor가 아닙니다.'),const SizedBox(height:12),SizedBox(width:double.infinity,child:button('닫기',()=>Navigator.pop(context),primary:true))]))));}
}

class ComparePage extends StatefulWidget{final SwingStore store;const ComparePage({super.key,required this.store});@override State<ComparePage> createState()=>_ComparePageState();}
class _ComparePageState extends State<ComparePage>{
 final players=<VideoPlayerController?>[null,null];final records=<SwingRecord?>[null,null];final generations=[0,0];double speed=1;bool linked=true;
 @override void dispose(){for(final p in players)p?.dispose();super.dispose();}
 void refresh(){if(mounted)setState((){});}
 Future<void> choose(int side)async{final item=await showModalBottomSheet<SwingRecord>(context:context,showDragHandle:true,builder:(c)=>SafeArea(child:ListView(children:[const Padding(padding:EdgeInsets.all(16),child:Text('비교 영상 선택',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold))),if(widget.store.records.isEmpty)const ListTile(title:Text('먼저 홈에서 영상을 가져오세요.')),for(final r in widget.store.records)ListTile(leading:const Icon(Icons.play_circle_outline),title:Text(r.name),subtitle:Text(timeText(r.durationMs)),onTap:()=>Navigator.pop(c,r))])));if(item==null||!mounted)return;final g=++generations[side];final old=players[side];if(old!=null){old.removeListener(refresh);await old.dispose();}if(!mounted||g!=generations[side])return;final p=VideoPlayerController.file(widget.store.file(item));setState((){players[side]=p;records[side]=item;});try{await p.initialize();if(!mounted||g!=generations[side])return;await p.setPlaybackSpeed(speed);p.addListener(refresh);refresh();}catch(_){if(mounted&&g==generations[side])ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('비교 영상을 재생할 수 없습니다.')));}}
 Iterable<VideoPlayerController> get active=>players.whereType<VideoPlayerController>().where((p)=>p.value.isInitialized);
 Future<void> seekSide(int side,double value)async{final p=players[side];if(p==null||!p.value.isInitialized)return;final delta=value.round()-p.value.position.inMilliseconds;final other=players[1-side];await p.pause();await p.seekTo(Duration(milliseconds:value.round()));if(linked&&other!=null&&other.value.isInitialized){await other.pause();await other.seekTo(Duration(milliseconds:(other.value.position.inMilliseconds+delta).clamp(0,other.value.duration.inMilliseconds).toInt()));}}
 Future<void> swapPlay()async{final running=active.any((p)=>p.value.isPlaying);for(final p in active){if(running){await p.pause();}else{if(p.value.position>=p.value.duration)await p.seekTo(Duration.zero);await p.play();}}}
 Future<void> shift(int delta)async{for(final p in active){await p.pause();await p.seekTo(Duration(milliseconds:(p.value.position.inMilliseconds+delta).clamp(0,p.value.duration.inMilliseconds).toInt()));}}
 Future<void> setSpeed(double v)async{for(final p in active){try{await p.setPlaybackSpeed(v);}catch(_){}}if(mounted)setState(()=>speed=v);}
 bool canJump(String key){
   for(var i=0;i<2;i++){final p=players[i],r=records[i];final t=r?.phases[key];if(p==null||!p.value.isInitialized||t==null||t<0||t>p.value.duration.inMilliseconds)return false;}
   return true;
 }
 Future<void> jumpPhase(String key)async{
   if(!canJump(key))return;
   for(var i=0;i<2;i++){final p=players[i]!;await p.pause();await p.seekTo(Duration(milliseconds:records[i]!.phases[key]!));}
 }
 Future<void> compareReport()async{
   final a=records[0],b=records[1];if(a==null||b==null)return;
   for(final p in active){await p.pause();}
   if(!mounted)return;
   await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SwingReportPage(record:a,reference:b)));
 }
 Widget pane(int i){final p=players[i];final valid=p?.value.isInitialized??false;return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text(i==0?'A · MY SWING':'B · REFERENCE',style:const TextStyle(fontSize:11,color:accent,fontWeight:FontWeight.w800)),const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(13),child:valid?VideoSurface(player:p!,maxHeight:235):Container(height:190,color:Colors.black,child:Center(child:p==null?const Icon(Icons.video_library_outlined,color:muted):p.value.hasError?const Icon(Icons.error_outline,color:muted):const CircularProgressIndicator()))),Text(records[i]?.name??'영상 없음',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:muted)),button('영상 ${i==0?'A':'B'} 선택',()=>choose(i)),if(valid)Slider(value:p!.value.position.inMilliseconds.clamp(0,math.max(1,p.value.duration.inMilliseconds)).toDouble(),max:math.max(1,p.value.duration.inMilliseconds).toDouble(),onChanged:(v)=>seekSide(i,v))]);}
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(18),children:[const Text('스윙 비교',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),hint('같은 촬영 방향의 두 영상에서 확인한 구간 마커와 움직임을 비교하세요.'),const SizedBox(height:13),Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:pane(0)),const SizedBox(width:9),Expanded(child:pane(1))]),const SizedBox(height:10),box(Column(children:[Row(children:[Expanded(child:button('−1s',()=>shift(-1000))),const SizedBox(width:6),Expanded(child:button(active.any((p)=>p.value.isPlaying)?'정지':'재생',swapPlay,primary:true,icon:Icons.play_arrow)),const SizedBox(width:6),Expanded(child:button('+1s',()=>shift(1000)))]),SwitchListTile(contentPadding:EdgeInsets.zero,value:linked,onChanged:(v)=>setState(()=>linked=v),title:const Text('시간 이동 연동',style:TextStyle(fontSize:13))),Wrap(spacing:7,children:[for(final v in [.25,.5,1.0])ChoiceChip(label:Text('${v}×'),selected:v==speed,onSelected:(_)=>setSpeed(v))]),hint('서로 길이가 다른 영상의 동시 재생입니다. 프레임 단위 정밀 동기화는 지원하지 않습니다.')])) ,section('동일 구간으로 이동'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Wrap(spacing:8,runSpacing:5,children:[for(final key in ['P1','P4','P7'])button(key,canJump(key)?()=>jumpPhase(key):null)]),hint('두 영상의 확인된 각 구간 마커로 각각 이동합니다. 마커가 없으면 해당 버튼은 비활성입니다.')])),section('데이터 비교 리포트'),box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[hint('AI 연속 분석을 저장한 두 영상을 선택하고 동일한 촬영 조건을 확인하세요.'),const SizedBox(height:10),SizedBox(width:double.infinity,child:button('구간별 데이터 비교',records[0]!=null&&records[1]!=null&&records[0]!.id!=records[1]!.id?compareReport:null,primary:true,icon:Icons.assessment_outlined))]))]);}
