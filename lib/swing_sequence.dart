import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:video_player/video_player.dart';
import 'pose_analysis.dart';
import 'swing_sequence_math.dart';
import 'swing_store.dart';

const _accent=Color(0xffb9f34d), _cyan=Color(0xff70d9ee), _muted=Color(0xffa7b3bb);
String _time(int ms)=>'${(ms/1000).toStringAsFixed(2)}초';
const _candidateNames={'P1':'어드레스','P4':'탑','P7':'임팩트 근처'};

class TrackSample {
  final int timeMs;
  final double? aspect, wristHeight;
  final Map<String, List<double>> points;
  const TrackSample(this.timeMs,this.aspect,this.wristHeight,this.points);
  factory TrackSample.empty(int timeMs)=>TrackSample(timeMs,null,null,{});
  factory TrackSample.fromPose(PoseFrame frame,bool rightHanded){
    final pts=<String,List<double>>{};
    for(final type in PoseLandmarkType.values){
      final p=frame.landmark(type);
      if(p!=null && p.x.isFinite && p.y.isFinite && p.x>=0 && p.x<=frame.size.width && p.y>=0 && p.y<=frame.size.height){
        pts[type.name]=[p.x/frame.size.width,p.y/frame.size.height];
      }
    }
    double? height;
    final lS=pts['leftShoulder'],rS=pts['rightShoulder'],lH=pts['leftHip'],rH=pts['rightHip'];
    final wrist=pts[rightHanded?'leftWrist':'rightWrist'];
    if(lS!=null&&rS!=null&&lH!=null&&rH!=null&&wrist!=null){
      final hipY=(lH[1]+rH[1])/2,shoulderY=(lS[1]+rS[1])/2;
      final dx=((lH[0]+rH[0]-lS[0]-rS[0])/2)*frame.size.width;
      final dy=(hipY-shoulderY)*frame.size.height;
      final torso=math.sqrt(dx*dx+dy*dy);
      if(torso>frame.size.height*.06)height=(hipY-wrist[1])*frame.size.height/torso;
    }
    return TrackSample(frame.timeMs,frame.size.width/frame.size.height,height,pts);
  }
  factory TrackSample.fromJson(Map<String,dynamic> j)=>TrackSample(
    j['timeMs'] as int,(j['aspect'] as num?)?.toDouble(),(j['wristHeight'] as num?)?.toDouble(),
    (j['points'] as Map).map((k,v)=>MapEntry(k as String,(v as List).map((n)=>(n as num).toDouble()).toList())));
  Map<String,dynamic> toJson()=>{'timeMs':timeMs,'aspect':aspect,'wristHeight':wristHeight,'points':points};
}

class SequenceTrack {
  final int start,end;
  final bool faceOn,rightHanded;
  final List<TrackSample> samples;
  final Map<String,int> candidates;
  final String reason;
  const SequenceTrack(this.start,this.end,this.faceOn,this.rightHanded,this.samples,this.candidates,this.reason);
  factory SequenceTrack.fromJson(Map<String,dynamic> j)=>SequenceTrack(
    j['start'] as int,j['end'] as int,j['faceOn'] as bool,j['rightHanded'] as bool,
    (j['samples'] as List).map((s)=>TrackSample.fromJson(Map<String,dynamic>.from(s as Map))).toList(),
    Map<String,int>.from(j['candidates'] as Map),j['reason'] as String);
  Map<String,dynamic> toJson()=>{'version':1,'start':start,'end':end,'faceOn':faceOn,'rightHanded':rightHanded,
    'samples':samples.map((s)=>s.toJson()).toList(),'candidates':candidates,'reason':reason};
  int get detected=>samples.where((s)=>s.points.length>=8).length;
  int get usable=>samples.where((s)=>s.wristHeight!=null).length;
}

class SwingSequencePage extends StatefulWidget {
  final File video;
  final SwingRecord record;
  final int initialMs;
  final Future<void> Function() changed;
  const SwingSequencePage({super.key,required this.video,required this.record,required this.initialMs,required this.changed});
  @override State<SwingSequencePage> createState()=>_SwingSequencePageState();
}

class _SwingSequencePageState extends State<SwingSequencePage>{
  late final VideoPlayerController _player;
  late int start,end;
  bool faceOn=true,rightHanded=true,running=false,cancelled=false,previewing=false,ready=false,applying=false;
  String? error;
  int done=0,total=0,sampleIndex=0,failed=0;
  SequenceTrack? track;
  final _previewKey=GlobalKey();
  final selected=<String>{};
  final edited=<String,int>{};
  @override void initState(){
    super.initState();
    final duration=widget.record.durationMs;
    start=(widget.initialMs-1000).clamp(0,math.max(0,duration-1)).toInt();
    end=math.min(duration,start+6000);
    if(duration<=8000){start=0;end=duration;}
    if(widget.record.sequence.isNotEmpty){
      try{
        final saved=SequenceTrack.fromJson(widget.record.sequence);
        if(saved.samples.isNotEmpty && saved.end<=duration && saved.start>=0 && saved.start<saved.end){
          track=saved;start=saved.start;end=saved.end;faceOn=saved.faceOn;rightHanded=saved.rightHanded;
          edited.addAll(saved.candidates);
        }
      }catch(_){/* Old or invalid analysis does not block the video. */}
    }
    _player=VideoPlayerController.file(widget.video);
    _init();
  }
  Future<void> _init()async{
    try{await _player.initialize();if(!mounted)return;
      _player.addListener(_refresh);
      await _player.seekTo(Duration(milliseconds:start));
      if(mounted)setState(()=>ready=true);
    }catch(_){if(mounted)setState(()=>error='동영상을 재생할 수 없습니다.');}
  }
  void _refresh(){if(mounted)setState((){});}
  @override void dispose(){cancelled=true;_player.removeListener(_refresh);unawaited(_player.dispose());super.dispose();}
  void _toast(String message){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));}
  Future<void> _seek(int ms)async{if(!ready)return;await _player.pause();await _player.seekTo(Duration(milliseconds:ms.clamp(0,_player.value.duration.inMilliseconds).toInt()));}
  Future<void> _jumpTo(int ms)async{await _seek(ms);if(!mounted)return;final c=_previewKey.currentContext;if(c!=null)await Scrollable.ensureVisible(c,duration:const Duration(milliseconds:250),alignment:.1);}
  Future<void> _play()async{
    if(_player.value.isPlaying){await _player.pause();return;}
    if(_player.value.position>=_player.value.duration)await _player.seekTo(Duration.zero);
    await _player.play();
  }
  Future<void> _scan()async{
    if(running||!ready)return;
    if(end-start<1200 || end-start>8000){_toast('어드레스부터 팔로스루까지 1.2~8초 구간을 선택하세요.');return;}
    final times=sampleTimes(start,end);
    final scanStart=start,scanEnd=end,scanFace=faceOn,scanHand=rightHanded;
    setState((){running=true;cancelled=false;done=0;total=times.length;failed=0;});
    final detector=PoseDetector(options:PoseDetectorOptions(mode:PoseDetectionMode.single,model:PoseDetectionModel.base));
    final samples=<TrackSample>[];
    try{
      await _player.pause();
      for(final t in times){
        if(cancelled||!mounted)break;
        TrackSample sample;
        try{sample=TrackSample.fromPose(await analyzePose(widget.video,t,sharedDetector:detector),scanHand);}
        catch(_){sample=TrackSample.empty(t);failed++;}
        if(cancelled||!mounted)break;
        samples.add(sample);
        setState(()=>done=samples.length);
      }
      if(cancelled||!mounted)return;
      if(samples.every((s)=>s.points.isEmpty)){
        _toast('관절을 검출하지 못했습니다. 영상 품질과 촬영 범위를 확인하세요.');return;
      }
      final result=scanFace?estimateCandidates(samples.map((s)=>WristSample(s.timeMs,s.wristHeight)).toList()):
        const CandidateResult({},'측면 영상은 자세 추적만 지원합니다. 구간은 수동으로 기록하세요.');
      final newTrack=SequenceTrack(scanStart,scanEnd,scanFace,scanHand,samples,result.phases,result.reason);
      setState((){track=newTrack;sampleIndex=0;selected.clear();edited..clear()..addAll(result.phases);});
      widget.record.sequence..clear()..addAll(newTrack.toJson());
      await widget.changed();
      if(mounted)_toast('관절 추적 분석을 완료했습니다.');
    }catch(_){_toast('연속 분석 중 문제가 발생했습니다. 짧은 구간으로 다시 시도하세요.');}
    finally{
      try{await detector.close();}catch(_){}
      if(mounted)setState(()=>running=false);
    }
  }
  Future<void> _samplePreview(TrackSample sample)async{
    if(previewing||sample.points.isEmpty)return;
    setState(()=>previewing=true);
    try{
      await _player.pause();
      final bytes=await extractFrameJpeg(widget.video,sample.timeMs);
      if(!mounted)return;
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,
        builder:(context)=>SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
          Text('관절 샘플 · ${_time(sample.timeMs)}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),_SampleImage(bytes:bytes,sample:sample),
          const SizedBox(height:8),const Text('추출된 근접 시간 이미지에 감지 좌표를 표시합니다. 원본의 정확한 프레임 번호는 아닙니다.',style:TextStyle(color:_muted,fontSize:12)),
        ]))));
    }catch(_){_toast('샘플 이미지를 가져오지 못했습니다.');}
    finally{if(mounted)setState(()=>previewing=false);}
  }
  Future<void> _apply()async{
    if(selected.isEmpty||applying)return;
    final proposed=Map<String,int>.from(widget.record.phases);
    for(final k in selected){proposed[k]=edited[k]!;}
    int? last;
    for(var i=1;i<=8;i++){
      final t=proposed['P$i'];
      if(t==null)continue;
      if(last!=null&&t<=last){_toast('기존 마커와 시간 순서가 겹칩니다. 수동 마커를 수정한 뒤 다시 적용하세요.');return;}
      last=t;
    }
    final replace=selected.any(widget.record.phases.containsKey);
    if(replace){
      final confirm=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('기존 마커 변경'),content:const Text('선택한 구간의 기존 마커를 확인한 시간으로 수정할까요?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('적용'))]));
      if(confirm!=true||!mounted)return;
    }
    setState(()=>applying=true);
    try{
      widget.record.phases..clear()..addAll(proposed);
      await widget.changed();
      if(mounted){setState(()=>selected.clear());_toast('확인한 마커를 스윙 분석에 적용했습니다.');}
    }finally{if(mounted)setState(()=>applying=false);}
  }
  Widget _panel(Widget child)=>Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xff171e24),borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xff2e3943))),child:child);
  Widget _hint(String s)=>Text(s,style:const TextStyle(color:_muted,fontSize:12,height:1.45));
  Widget _heading(String s)=>Padding(padding:const EdgeInsets.only(top:22,bottom:10),child:Text(s,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800)));
  @override Widget build(BuildContext context){
    final data=track, duration=widget.record.durationMs;
    final pos=ready?_player.value.position.inMilliseconds.clamp(0,duration).toDouble():0.0;
    return Scaffold(appBar:AppBar(title:const Text('AI 연속 스윙 분석')),
      body:SafeArea(child:error!=null?Center(child:Text(error!)):!ready?const Center(child:CircularProgressIndicator()):
      ListView(padding:const EdgeInsets.all(16),children:[
        const Text('스윙 영상 구간 선택',style:TextStyle(fontSize:24,fontWeight:FontWeight.w900)),
        const SizedBox(height:6),_hint('스윙 전 정지된 어드레스부터 팔로스루까지 한 번의 스윙이 전신으로 보이도록 선택하세요.'),
        const SizedBox(height:10),
        LayoutBuilder(key:_previewKey,builder:(c,k){final ar=_player.value.aspectRatio;final ratio=ar>0?ar:1.0;final h=math.min(310.0,k.maxWidth/ratio);return Center(child:ClipRRect(borderRadius:BorderRadius.circular(12),child:SizedBox(width:h*ratio,height:h,child:VideoPlayer(_player))));}),
        Row(children:[IconButton(onPressed:running?null:_play,icon:Icon(_player.value.isPlaying?Icons.pause:Icons.play_arrow)),Expanded(child:Slider(value:pos,max:duration.toDouble(),onChanged:running?null:(v)=>_seek(v.round()))),Text(_time(pos.round()),style:const TextStyle(fontSize:12))]),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${_time(start)} – ${_time(end)}',style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
          RangeSlider(values:RangeValues(start.toDouble(),end.toDouble()),min:0,max:duration.toDouble(),onChanged:running?null:(v)=>setState((){start=v.start.round();end=v.end.round();})),
          _hint('분석 구간 1.2~8초 · 80ms 간격 · 최대 100개 샘플'),
          const SizedBox(height:9),
          const Text('촬영 방향',style:TextStyle(fontWeight:FontWeight.w700)),
          Wrap(spacing:8,children:[ChoiceChip(label:const Text('정면'),selected:faceOn,onSelected:running?null:(_)=>setState(()=>faceOn=true)),ChoiceChip(label:const Text('측면'),selected:!faceOn,onSelected:running?null:(_)=>setState(()=>faceOn=false))]),
          const Text('스윙 방향',style:TextStyle(fontWeight:FontWeight.w700)),
          Wrap(spacing:8,children:[ChoiceChip(label:const Text('오른손잡이'),selected:rightHanded,onSelected:running?null:(_)=>setState(()=>rightHanded=true)),ChoiceChip(label:const Text('왼손잡이'),selected:!rightHanded,onSelected:running?null:(_)=>setState(()=>rightHanded=false))]),
          if(running)...[const SizedBox(height:10),LinearProgressIndicator(value:total==0?null:done/total),const SizedBox(height:6),Text('관절 분석 중 $done / $total · 추출 실패 $failed'),SizedBox(width:double.infinity,child:OutlinedButton(onPressed:cancelled?null:()=>setState(()=>cancelled=true),child:Text(cancelled?'중단 중…':'분석 중단')))]
          else SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_scan,icon:const Icon(Icons.auto_awesome),label:const Text('AI 구간 분석 시작'))),
          _hint('서버에 영상을 보내지 않습니다. 분석 시간은 기기와 영상 형식에 따라 달라집니다.'),
        ])),
        if(data!=null&&!running)...[
          _heading('관절 추적 결과'),
          _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${data.detected} / ${data.samples.length} 샘플',style:const TextStyle(color:_accent,fontSize:26,fontWeight:FontWeight.w900)),
            _hint('8개 이상 관절이 감지된 샘플 · 손목 높이 유효 ${data.usable}개 · ${data.faceOn?'정면':'측면'} · ${data.rightHanded?'오른손잡이':'왼손잡이'}'),
            const SizedBox(height:10),const Text('리드 손목 높이 변화',style:TextStyle(fontWeight:FontWeight.bold)),
            _hint('골반 기준 화면상 높이 / 몸통 길이 · 실제 3D 거리 아님'),
            const SizedBox(height:8),SizedBox(height:160,width:double.infinity,child:CustomPaint(painter:_HeightPlot(data,edited,sampleIndex))),
            if(data.samples.length>1)Slider(value:sampleIndex.clamp(0,data.samples.length-1).toDouble(),max:(data.samples.length-1).toDouble(),divisions:data.samples.length-1,onChanged:(v){setState(()=>sampleIndex=v.round());unawaited(_seek(data.samples[sampleIndex].timeMs));}),
            Text('샘플 ${_time(data.samples[sampleIndex].timeMs)} · 관절 ${data.samples[sampleIndex].points.length}/33'),
            SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:previewing||data.samples[sampleIndex].points.isEmpty?null:()=>_samplePreview(data.samples[sampleIndex]),icon:const Icon(Icons.accessibility_new),label:Text(previewing?'불러오는 중…':'추출 이미지와 관절 확인'))),
          ])),
          _heading('스윙 구간 후보 검토'),
          _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            _hint(data.reason),
            if(edited.isEmpty)const Padding(padding:EdgeInsets.only(top:12),child:Text('자동 후보 없음 · 기존 수동 마킹을 사용하세요.')),
            for(final entry in edited.entries)...[
              const Divider(),
              Row(children:[
                Checkbox(value:selected.contains(entry.key),onChanged:applying?null:(v)=>setState((){if(v==true){selected.add(entry.key);}else{selected.remove(entry.key);}})),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${entry.key} · ${_candidateNames[entry.key]}',style:const TextStyle(fontWeight:FontWeight.w700)),Text(_time(entry.value),style:const TextStyle(color:_accent))])),
                IconButton(tooltip:'후보 영상 위치로 이동',onPressed:()=>_jumpTo(entry.value),icon:const Icon(Icons.play_circle_outline)),
                TextButton(onPressed:applying?null:()=>setState((){edited[entry.key]=_player.value.position.inMilliseconds.clamp(0,duration-1).toInt();selected.remove(entry.key);}),child:const Text('현재 위치')),
              ]),
            ],
            if(edited.isNotEmpty)...[const SizedBox(height:10),_hint('후보를 영상으로 확인하세요. 현재 위치 버튼으로 보정한 뒤 체크한 마커만 적용합니다. P7은 공 타격을 직접 검출한 것이 아닙니다.'),
              SizedBox(width:double.infinity,child:FilledButton(onPressed:selected.isEmpty||applying?null:_apply,child:Text('선택한 ${selected.length}개 마커 적용')))],
          ])),
        ],
      ])));
  }
}

class _SampleImage extends StatelessWidget {
  final Uint8List bytes;
  final TrackSample sample;
  const _SampleImage({required this.bytes,required this.sample});
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,k){
    final ar=sample.aspect??1.0;final h=math.min(360.0,k.maxWidth/ar);
    return Center(child:SizedBox(width:h*ar,height:h,child:Stack(fit:StackFit.expand,children:[Image.memory(bytes,fit:BoxFit.fill),CustomPaint(painter:_JointPainter(sample))])));
  });
}
class _JointPainter extends CustomPainter{
  final TrackSample sample;
  _JointPainter(this.sample);
  @override void paint(Canvas canvas,Size size){
    Offset at(List<double> p)=>Offset(p[0]*size.width,p[1]*size.height);
    final line=Paint()..color=_accent..strokeWidth=2.3..strokeCap=StrokeCap.round;
    for(final edge in poseConnections){
      final a=sample.points[edge[0].name],b=sample.points[edge[1].name];
      if(a!=null&&b!=null)canvas.drawLine(at(a),at(b),line);
    }
    final dot=Paint()..color=_cyan;
    for(final p in sample.points.values){canvas.drawCircle(at(p),3,dot);}
  }
  @override bool shouldRepaint(covariant _JointPainter old)=>old.sample!=sample;
}
class _HeightPlot extends CustomPainter{
  final SequenceTrack track;
  final Map<String,int> phases;
  final int selected;
  _HeightPlot(this.track,this.phases,this.selected);
  @override void paint(Canvas canvas,Size size){
    final samples=track.samples,valid=samples.map((s)=>s.wristHeight).whereType<double>().toList();
    if(valid.isEmpty)return;
    final min=valid.reduce((a,b)=>math.min(a,b))-.1,max=valid.reduce((a,b)=>math.max(a,b))+.1;
    const top=14.0,bottom=18.0;
    final h=math.max(1.0,size.height-top-bottom);
    double x(int t)=>((t-track.start)/(track.end-track.start)).clamp(0.0,1.0).toDouble()*size.width;
    double y(double v)=>top+(max-v)/(max-min)*h;
    final grid=Paint()..color=const Color(0xff344048)..strokeWidth=1;
    for(var i=0;i<=4;i++){final yy=top+h*i/4;canvas.drawLine(Offset(0,yy),Offset(size.width,yy),grid);}
    final paint=Paint()..color=_cyan..strokeWidth=2.5..strokeCap=StrokeCap.round;
    Offset? prev;
    for(final s in samples){
      final v=s.wristHeight;
      if(v==null){prev=null;continue;}
      final p=Offset(x(s.timeMs),y(v));if(prev!=null)canvas.drawLine(prev,p,paint);canvas.drawCircle(p,1.8,paint);prev=p;
    }
    for(final item in phases.entries){
      final xx=x(item.value);final p=Paint()..color=_accent.withValues(alpha:.8)..strokeWidth=1;
      canvas.drawLine(Offset(xx,0),Offset(xx,size.height-bottom),p);
      final t=TextPainter(text:TextSpan(text:item.key,style:const TextStyle(color:_accent,fontSize:11,fontWeight:FontWeight.bold)),textDirection:TextDirection.ltr)..layout();
      t.paint(canvas,Offset((xx-t.width/2).clamp(0.0,math.max(0,size.width-t.width)).toDouble(),0));
    }
    final xx=x(samples[selected.clamp(0,samples.length-1).toInt()].timeMs);
    canvas.drawLine(Offset(xx,0),Offset(xx,size.height-bottom),Paint()..color=Colors.white..strokeWidth=1.2);
  }
  @override bool shouldRepaint(covariant _HeightPlot old)=>true;
}
