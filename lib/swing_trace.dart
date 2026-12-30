import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'pose_analysis.dart';
import 'swing_store.dart';
import 'swing_trace_model.dart';

const _club = Color(0xff70d9ee), _ball = Color(0xffffce60), _muted = Color(0xffa7b3bb);
String _name(TraceTarget t) => t == TraceTarget.club ? '클럽 헤드' : '골프공';
Color _color(TraceTarget t) => t == TraceTarget.club ? _club : _ball;
String _time(int ms) => '${(ms/1000).toStringAsFixed(3)}초';
String _origin(TracePoint? p) => p == null ? '미기록' : switch(p.origin) {TraceOrigin.manual=>'직접 확인',TraceOrigin.candidate=>'자동 후보',TraceOrigin.missing=>'미검출 / 제외'};

class _Extracted {
  final Uint8List jpeg;
  final PixelFrame frame;
  const _Extracted(this.jpeg,this.frame);
  double get aspect => frame.width/frame.height;
}
Future<_Extracted> _extract(File file,int ms) async {
  final bytes=await extractFrameJpeg(file,ms);
  final codec=await ui.instantiateImageCodec(bytes);
  try {
    final info=await codec.getNextFrame();
    try {
      final image=info.image;
      final data=await image.toByteData(format:ui.ImageByteFormat.rawRgba);
      if(data==null)throw StateError('영상 픽셀을 읽지 못했습니다.');
      return _Extracted(bytes,PixelFrame(image.width,image.height,data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes)));
    }finally{info.image.dispose();}
  }finally{codec.dispose();}
}

class SwingTracePage extends StatefulWidget {
  final SwingRecord record;
  final File video;
  final int initialMs;
  final Future<void> Function() save;
  const SwingTracePage({super.key,required this.record,required this.video,required this.initialMs,required this.save});
  @override State<SwingTracePage> createState()=>_SwingTracePageState();
}
class _SwingTracePageState extends State<SwingTracePage> {
  late final SwingTrace trace;
  late int requested;
  int? shown;
  _Extracted? image;
  TraceTarget target=TraceTarget.club;
  int step=50,radius=9,lengthMs=1500;
  bool loading=false,running=false,cancelled=false,saving=false,dirty=false,whole=false;
  int done=0,total=0;
  String status='시간을 선택하고 추출된 이미지에서 물체 중심을 터치하세요.';
  final zoom=TransformationController();
  int get maxTime=>math.max(0,widget.record.durationMs-1);
  bool get busy=>loading||running||saving;
  bool get editable=>!busy && image!=null && shown==requested;
  TracePoint? get here=>trace.at(target,requested);
  @override void initState(){
    super.initState();
    trace=SwingTrace.fromJson(widget.record.trace,widget.record.durationMs);
    requested=widget.initialMs.clamp(0,maxTime).toInt();
    _load(requested);
  }
  @override void dispose(){cancelled=true;zoom.dispose();super.dispose();}
  Future<void> _load(int ms)async{
    if(busy)return;
    final t=ms.clamp(0,maxTime).toInt();
    setState((){requested=t;loading=true;});
    try{
      final next=await _extract(widget.video,t);
      if(mounted)setState((){image=next;shown=t;status='${_time(t)} · ${_origin(trace.at(target,t))}';});
    }catch(_){if(mounted)setState((){image=null;shown=null;status='이미지 추출 실패. 다른 시간으로 이동하세요.';});}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _save()async{
    if(saving||!dirty)return;
    final previous=Map<String,dynamic>.from(widget.record.trace);
    setState(()=>saving=true);
    try{
      widget.record.trace..clear()..addAll(trace.toJson());
      await widget.save();
      if(mounted)setState(()=>dirty=false);
    }catch(_){
      widget.record.trace..clear()..addAll(previous);
      if(mounted)setState(()=>status='저장 실패 · 다시 저장을 눌러주세요.');
    }finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> _point(double x,double y)async{
    if(!editable)return;
    if(!trace.put(target,TracePoint(requested,x.clamp(0.0,1.0).toDouble(),y.clamp(0.0,1.0).toDouble(),TraceOrigin.manual))){
      setState(()=>status='대상별 최대 ${SwingTrace.maxPoints}개 기록입니다. 일부 기록을 지운 뒤 시도하세요.');return;
    }
    setState((){dirty=true;status='${_name(target)} · ${_time(requested)} 직접 확인';});
    await _save();
  }
  Future<void> _markMissing()async{
    if(!editable)return;
    if(!trace.put(target,TracePoint.missing(requested))){setState(()=>status='기록 한도에 도달했습니다.');return;}
    setState((){dirty=true;status='${_time(requested)} 미검출 / 제외 · 이 구간의 선을 끊습니다.';});await _save();
  }
  Future<void> _clear()async{
    if(busy)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('${_name(target)} 궤적 삭제'),content:const Text('선택한 대상의 궤적만 삭제됩니다. 원본 영상과 기존 자세 분석은 유지됩니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('삭제'))]));
    if(yes!=true||!mounted)return;
    trace.clear(target);setState((){dirty=true;status='선택한 궤적을 삭제했습니다.';});await _save();
  }
  Future<void> _scan()async{
    final seed=here,first=image;
    if(!editable||seed==null||seed.origin!=TraceOrigin.manual||first==null)return;
    final template=makeTraceTemplate(first.frame,seed.x!,seed.y!,radius);
    if(template==null){setState(()=>status='시작점 주변 대비가 부족하거나 화면 경계입니다. 반경을 조절하고 물체를 다시 지정하세요.');return;}
    final future=trace.points(target).where((p)=>p.timeMs>seed.timeMs).toList();
    final available=SwingTrace.maxPoints-trace.points(target).length;
    final end=math.min(widget.record.durationMs,math.min(seed.timeMs+lengthMs+1,future.isEmpty?widget.record.durationMs:future.first.timeMs));
    final times=traceTimes(seed.timeMs,end,step,limit:math.min(60,available));
    if(times.isEmpty){setState(()=>status='추적 가능한 다음 구간이 없습니다. 기존 기록 앞에서 멈추거나, 기록 한도 또는 영상 끝에 도달했습니다.');return;}
    final scanTarget=target;
    var x=seed.x!,y=seed.y!;
    var result='후보 탐색 완료 · 자동 후보를 직접 검토하세요.';
    setState((){running=true;cancelled=false;done=0;total=times.length;status='영상 패턴 탐색 중…';});
    try{
      for(final t in times){
        if(cancelled||!mounted)break;
        _Extracted next;
        try{next=await _extract(widget.video,t);}catch(_){
          if(cancelled||!mounted)break;
          trace.put(scanTarget,TracePoint.missing(t));
          setState((){dirty=true;requested=t;shown=null;image=null;done++;});
          result='이미지 추출 실패 · 해당 위치는 미검출로 기록했습니다.';break;
        }
        if(cancelled||!mounted)break;
        final search=(math.max(next.frame.width,next.frame.height)*.09).round().clamp(18,130).toInt();
        final match=await compute(matchTrace,TraceMatchRequest(next.frame,template,x,y,search));
        if(cancelled||!mounted)break;
        final p=match.found?TracePoint(t,match.x,match.y,TraceOrigin.candidate):TracePoint.missing(t);
        trace.put(scanTarget,p);
        setState((){dirty=true;requested=t;shown=t;image=next;done++;status='후보 탐색 $done / $total';});
        if(!match.found){result='${match.reason} · 이 프레임에서 직접 위치를 지정하면 이어서 탐색할 수 있습니다.';break;}
        x=match.x!;y=match.y!;
      }
      if(cancelled)result='중단 · 현재까지의 후보만 보관합니다.';
    }catch(_){result='추적을 완료하지 못했습니다. 기존 후보를 검토하거나 직접 지정하세요.';}
    finally{
      if(mounted){setState((){running=false;status=result;});await _save();}
    }
  }
  Future<void> _confirmCandidate()async{
    final p=here;if(!editable||p==null||p.origin!=TraceOrigin.candidate)return;
    await _point(p.x!,p.y!);
  }
  void _adjacent(bool next){
    final points=trace.points(target);
    final eligible=points.where((p)=>next?p.timeMs>requested:p.timeMs<requested).toList();
    if(eligible.isNotEmpty)unawaited(_load(next?eligible.first.timeMs:eligible.last.timeMs));
  }
  Future<void> _preview()async{
    if(busy)return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_TracePlayback(video:widget.video,trace:trace,initialMs:requested,imageAspect:image?.aspect)));
  }
  Widget _hint(String text)=>Text(text,style:const TextStyle(color:_muted,fontSize:12,height:1.4));
  Widget _label(String text)=>Padding(padding:const EdgeInsets.only(top:16,bottom:8),child:Text(text,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w800)));
  Widget _frame(){
    final frame=image;
    if(frame==null)return SizedBox(height:180,child:Center(child:loading?const CircularProgressIndicator():const Text('추출된 이미지 없음')));
    return LayoutBuilder(builder:(context,k){
      final h=math.min(350.0,k.maxWidth/frame.aspect),w=h*frame.aspect;
      return Center(child:ClipRRect(borderRadius:BorderRadius.circular(12),child:SizedBox(width:w,height:h,child:InteractiveViewer(transformationController:zoom,minScale:1,maxScale:6,child:GestureDetector(
        behavior:HitTestBehavior.opaque,onTapUp:editable?(d)=>_point(d.localPosition.dx/w,d.localPosition.dy/h):null,
        child:Stack(fit:StackFit.expand,children:[Image.memory(frame.jpeg,fit:BoxFit.fill,gaplessPlayback:true),CustomPaint(painter:TracePainter(trace,shown!,whole:whole,selected:target)),if(loading)const Center(child:CircularProgressIndicator())]),
      )))));
    });
  }
  @override Widget build(BuildContext context){
    final pts=trace.points(target),manual=pts.where((p)=>p.origin==TraceOrigin.manual).length,candidates=pts.where((p)=>p.origin==TraceOrigin.candidate).length,missing=pts.where((p)=>!p.visible).length;
    return PopScope(canPop:!busy&&!dirty,onPopInvokedWithResult:(didPop,result)async{
      if(didPop||busy||!dirty)return;
      final discard=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('저장되지 않은 궤적'),content:const Text('저장을 다시 시도하거나 저장되지 않은 변경을 버리고 나갈 수 있습니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('계속 편집')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('변경 버리기'))]));
      if(discard==true&&context.mounted){setState(()=>dirty=false);Navigator.of(context).pop();}
    },child:Scaffold(appBar:AppBar(title:const Text('클럽 · 볼 트레이서'),actions:[IconButton(tooltip:'영상으로 궤적 보기',onPressed:busy||image==null?null:_preview,icon:const Icon(Icons.play_circle_outline))]),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('궤적 추적 실험실',style:TextStyle(fontSize:24,fontWeight:FontWeight.w900)),
      const SizedBox(height:6),_hint('고정 카메라, 선명한 클럽·공이 보이는 영상에서 사용하세요. 자동 후보는 실제 골프 물체의 AI 검출값이 아닙니다.'),
      const SizedBox(height:12),
      Wrap(spacing:8,children:[for(final t in TraceTarget.values)ChoiceChip(avatar:Icon(Icons.circle,color:_color(t),size:13),label:Text(_name(t)),selected:target==t,onSelected:busy?null:(_)=>setState((){target=t;radius=t==TraceTarget.club?9:5;status='${_name(t)} · ${_origin(here)}';}))]),
      const SizedBox(height:8),_frame(),
      Row(children:[Expanded(child:Text('${_time(requested)} · ${_origin(here)}',style:TextStyle(color:_color(target),fontWeight:FontWeight.w700))),IconButton(tooltip:'확대 초기화',onPressed:busy?null:()=>zoom.value=Matrix4.identity(),icon:const Icon(Icons.center_focus_strong))]),
      Slider(value:requested.toDouble(),max:math.max(1,maxTime).toDouble(),onChanged:busy?null:(v)=>setState(()=>requested=v.round().clamp(0,maxTime).toInt()),onChangeEnd:busy?null:(v)=>_load(v.round())),
      Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[IconButton(tooltip:'이전 기록',onPressed:busy||!pts.any((p)=>p.timeMs<requested)?null:()=>_adjacent(false),icon:const Icon(Icons.first_page)),OutlinedButton(onPressed:busy?null:()=>_load(requested-step),child:Text('−${step}ms')),OutlinedButton(onPressed:busy?null:()=>_load(requested+step),child:Text('+${step}ms')),IconButton(tooltip:'다음 기록',onPressed:busy||!pts.any((p)=>p.timeMs>requested)?null:()=>_adjacent(true),icon:const Icon(Icons.last_page))]),
      _hint('두 손가락으로 확대 후 물체 중심을 터치하세요. 시간은 디코더에 요청한 근접 이미지 시점이며 실제 프레임 번호가 아닙니다.'),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('전체 궤적 보기'),value:whole,onChanged:(v)=>setState(()=>whole=v)),
      Wrap(spacing:8,runSpacing:8,children:[FilledButton.tonalIcon(onPressed:editable&&here?.origin==TraceOrigin.candidate?_confirmCandidate:null,icon:const Icon(Icons.check),label:const Text('후보 확인')),OutlinedButton.icon(onPressed:editable?_markMissing:null,icon:const Icon(Icons.remove_circle_outline),label:const Text('미검출로 표시'))]),
      _label('반자동 이미지 추적'),
      _hint('직접 확인한 현재 위치에서 다음 프레임의 비슷한 RGB 패턴을 탐색합니다. 실패할 때 멈추며 기존 후속 기록을 덮어쓰지 않습니다.'),
      const SizedBox(height:8),const Text('샘플 간격'),Wrap(spacing:7,children:[for(final ms in [33,50,100])ChoiceChip(label:Text('${ms}ms'),selected:step==ms,onSelected:busy?null:(_)=>setState(()=>step=ms))]),
      const Text('추적 구간'),Wrap(spacing:7,children:[for(final ms in [500,1000,1500,2000])ChoiceChip(label:Text('${ms/1000}초'),selected:lengthMs==ms,onSelected:busy?null:(_)=>setState(()=>lengthMs=ms))]),
      Text('패턴 반경: ${radius}px',style:const TextStyle(fontWeight:FontWeight.w600)),Slider(min:3,max:24,divisions:21,value:radius.toDouble(),onChanged:busy?null:(v)=>setState(()=>radius=v.round())),_hint('작은 공은 작은 반경으로, 클럽 헤드는 더 큰 반경에서 시작해 보세요. 탐색 반경은 원본 추출 이미지 기준입니다.'),
      const SizedBox(height:10),
      if(running)...[LinearProgressIndicator(value:total==0?null:done/total),const SizedBox(height:6),Text('$done / $total 샘플'),OutlinedButton(onPressed:cancelled?null:()=>setState(()=>cancelled=true),child:Text(cancelled?'중단 중…':'추적 중단'))]
      else SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:editable&&here?.origin==TraceOrigin.manual?_scan:null,icon:const Icon(Icons.track_changes),label:const Text('다음 구간 자동 후보 추적'))),
      const SizedBox(height:9),Text(status,style:const TextStyle(color:_muted,fontSize:13)),
      _label('${_name(target)} 기록'),
      Row(children:[for(final pair in [('직접 확인',manual),('자동 후보',candidates),('미검출',missing)])Expanded(child:Column(children:[Text('${pair.$2}',style:TextStyle(fontWeight:FontWeight.w900,fontSize:24,color:_color(target))),Text(pair.$1,style:const TextStyle(fontSize:12,color:_muted))]))]),
      const SizedBox(height:10),_hint('실선은 직접 확인한 위치끼리의 연결, 점선은 자동 후보가 포함된 연결입니다. 160ms 초과 또는 미검출 구간에는 선을 그리지 않습니다.'),
      if(dirty)FilledButton.icon(onPressed:busy?null:_save,icon:const Icon(Icons.save),label:const Text('다시 저장')) else Text(saving?'저장 중…':'이 영상의 기록에 기기 내 저장됨',style:const TextStyle(color:_muted,fontSize:12)),
      OutlinedButton.icon(onPressed:busy||pts.isEmpty?null:_clear,icon:const Icon(Icons.delete_outline),label:Text('${_name(target)} 궤적 삭제')),
      _hint('영상은 외부로 업로드되지 않습니다. 빠른 스윙, 블러, 유사 배경, 화면 밖 공에는 실패할 수 있습니다. 이 기능은 2D 이미지상의 후보 궤적이며 실제 비거리, 스피드, 발사각, 스핀, 3D 경로 계산은 제공하지 않습니다.'),
    ]))));
  }
}

/// The painter receives image-sized bounds (not letterboxed screen bounds).
class TracePainter extends CustomPainter {
  final SwingTrace trace;
  final int ms;
  final bool whole;
  final TraceTarget? selected;
  TracePainter(this.trace,this.ms,{this.whole=false,this.selected});
  @override void paint(Canvas canvas,Size size){
    canvas.save();canvas.clipRect(Offset.zero&size);
    Offset at(TracePoint p)=>Offset(p.x!*size.width,p.y!*size.height);
    for(final target in TraceTarget.values){
      final color=_color(target),paint=Paint()..color=color..strokeWidth=2.4..strokeCap=StrokeCap.round;
      TracePoint? previous;
      for(final p in trace.points(target)){
        if(!whole&&p.timeMs>ms)break;
        if(!p.visible){previous=null;continue;}
        final dest=at(p);
        if(previous!=null&&canConnect(previous,p)){
          final src=at(previous);
          if(previous.origin==TraceOrigin.manual&&p.origin==TraceOrigin.manual){canvas.drawLine(src,dest,paint);}
          else{final delta=dest-src,len=delta.distance;if(len>0){for(var d=0.0;d<len;d+=9){canvas.drawLine(src+delta*(d/len),src+delta*(math.min(d+5,len)/len),paint);}}}
        }
        if(p.origin==TraceOrigin.manual)canvas.drawCircle(dest,2.4,paint);
        else canvas.drawCircle(dest,2.3,Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=1);
        if(p.timeMs==ms){canvas.drawCircle(dest,selected==target?8:6,Paint()..color=Colors.black..style=PaintingStyle.stroke..strokeWidth=4);canvas.drawCircle(dest,selected==target?8:6,Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=2);}
        previous=p;
      }
    }
    canvas.restore();
  }
  @override bool shouldRepaint(covariant TracePainter old)=>true;
}

class _TracePlayback extends StatefulWidget {
  final File video;
  final SwingTrace trace;
  final int initialMs;
  final double? imageAspect;
  const _TracePlayback({required this.video,required this.trace,required this.initialMs,required this.imageAspect});
  @override State<_TracePlayback> createState()=>_TracePlaybackState();
}
class _TracePlaybackState extends State<_TracePlayback>{
  late final VideoPlayerController player;
  bool ready=false,error=false,whole=false;
  double speed=1;
  @override void initState(){super.initState();player=VideoPlayerController.file(widget.video);_init();}
  Future<void> _init()async{try{await player.initialize();if(!mounted)return;await player.seekTo(Duration(milliseconds:widget.initialMs.clamp(0,player.value.duration.inMilliseconds).toInt()));if(!mounted)return;player.addListener(_refresh);setState(()=>ready=true);}catch(_){if(mounted)setState(()=>error=true);}}
  void _refresh(){if(mounted)setState((){});}
  @override void dispose(){player.removeListener(_refresh);unawaited(player.dispose());super.dispose();}
  Future<void> _seek(int ms)async{await player.pause();await player.seekTo(Duration(milliseconds:ms));}
  Future<void> _play()async{if(player.value.isPlaying){await player.pause();}else{if(player.value.position>=player.value.duration)await player.seekTo(Duration.zero);await player.play();}}
  Future<void> _speed(double v)async{try{await player.setPlaybackSpeed(v);if(mounted)setState(()=>speed=v);}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('이 재생 속도를 지원하지 않습니다.')));}}
  @override Widget build(BuildContext context){
    if(error||!ready)return Scaffold(appBar:AppBar(title:const Text('궤적 재생')),body:Center(child:error?const Text('영상을 재생할 수 없습니다.'):const CircularProgressIndicator()));
    final ar=player.value.aspectRatio>0?player.value.aspectRatio:1.0,ms=player.value.position.inMilliseconds,dur=math.max(1,player.value.duration.inMilliseconds);
    final aligned=widget.imageAspect!=null&&(ar/widget.imageAspect!-1).abs()<.04;
    return Scaffold(appBar:AppBar(title:const Text('궤적 재생')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      LayoutBuilder(builder:(c,k){final h=math.min(440.0,k.maxWidth/ar);return Center(child:SizedBox(width:h*ar,height:h,child:Stack(fit:StackFit.expand,children:[VideoPlayer(player),if(aligned)CustomPaint(painter:TracePainter(widget.trace,ms,whole:whole))])));}),
      Row(children:[IconButton(onPressed:_play,icon:Icon(player.value.isPlaying?Icons.pause:Icons.play_arrow)),Expanded(child:Slider(value:ms.clamp(0,dur).toDouble(),max:dur.toDouble(),onChanged:(v)=>_seek(v.round()))),Text(_time(ms))]),
      Wrap(spacing:8,children:[for(final v in [.25,.5,1.0])ChoiceChip(label:Text('$v×'),selected:speed==v,onSelected:(_)=>_speed(v))]),
      SwitchListTile(value:whole,onChanged:(v)=>setState(()=>whole=v),title:const Text('전체 궤적 보기')),
      const Text('청록색: 클럽 헤드 · 노란색: 골프공',style:TextStyle(color:_muted)),const SizedBox(height:8),
      Text(aligned?'추출 이미지와 재생 화면 방향이 다를 경우 위치가 어긋날 수 있습니다. 정확한 후보 검토는 이미지 편집 화면에서 하세요.':'추출 이미지와 재생 화면의 가로세로 비율이 달라 궤적을 숨겼습니다. 편집 화면에서 확인하세요.',style:const TextStyle(color:_muted,fontSize:13)),
    ])));
  }
}
