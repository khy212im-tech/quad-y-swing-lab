import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'swing_metrics.dart';
import 'swing_sequence.dart';
import 'swing_store.dart';

const _accent=Color(0xffb9f34d),_cyan=Color(0xff70d9ee),_muted=Color(0xffa7b3bb),_panelColor=Color(0xff171e24);
const _phaseKeys=['P1','P4','P7'];
const _phaseLabels=['어드레스','탑','임팩트'];

MetricReport? reportForRecord(SwingRecord record){
  try{
    if(record.sequence['version']!=1)return null;
    final data=SequenceTrack.fromJson(record.sequence);
    if(data.samples.isEmpty||data.start<0||data.end>record.durationMs||data.end<=data.start)return null;
    return buildMetricReport(samples:data.samples.map((s)=>MetricPose(s.timeMs,s.aspect,s.points)).toList(),faceOn:data.faceOn,rightHanded:data.rightHanded,
      start:data.start,end:data.end,appliedMarks:record.phases);
  }catch(_){return null;}
}

String _value(double? v,SwingMetric metric,{bool signed=false}){
  if(v==null)return '—';
  final decimals=metric.displacement?1:0;
  final prefix=signed&&v>0?'+':'';
  return '$prefix${v.toStringAsFixed(decimals)}${metric.unit}';
}
String _ms(int? t)=>t==null?'—':'${(t/1000).toStringAsFixed(2)}초';
String _capture(MetricReport r)=>'${r.faceOn?'정면':'측면'} · ${r.rightHanded?'오른손':'왼손'}';
Widget _panel(Widget child)=>Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:_panelColor,borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xff2e3943))),child:Material(type:MaterialType.transparency,child:child));
Widget _hint(String s)=>Text(s,style:const TextStyle(color:_muted,fontSize:12,height:1.5));
Widget _heading(String s)=>Padding(padding:const EdgeInsets.only(top:24,bottom:10),child:Text(s,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800)));

class SwingReportPage extends StatefulWidget{
  final SwingRecord record;
  final SwingRecord? reference;
  const SwingReportPage({super.key,required this.record,this.reference});
  @override State<SwingReportPage> createState()=>_SwingReportPageState();
}
class _SwingReportPageState extends State<SwingReportPage>{
  late final MetricReport? a,b;
  late SwingMetric selected;
  bool sameSetup=false;
  @override void initState(){
    super.initState();
    a=reportForRecord(widget.record);
    b=widget.reference==null?null:reportForRecord(widget.reference!);
    selected=a?.faceOn==true?SwingMetric.headShift:SwingMetric.leadElbow;
  }
  bool get comparing=>widget.reference!=null;
  bool get comparable=>a!=null&&b!=null&&compatibleReports(a!,b!)&&sameSetup;
  Widget _metricCard(String label,String value,String description)=>Expanded(child:_panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(color:_muted,fontSize:12)),const SizedBox(height:5),Text(value,style:const TextStyle(color:_accent,fontSize:23,fontWeight:FontWeight.w900)),const SizedBox(height:4),_hint(description)])));
  Widget _legend(String label,Color color)=>Row(mainAxisSize:MainAxisSize.min,children:[Container(width:14,height:4,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(2))),const SizedBox(width:6),Text(label,style:const TextStyle(fontSize:12))]);
  Widget _name(String label,SwingRecord r,MetricReport data,Color color)=>Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Container(width:10,height:10,margin:const EdgeInsets.only(top:5),decoration:BoxDecoration(color:color,shape:BoxShape.circle)),
    const SizedBox(width:8),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('$label · ${r.name}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w800)),_hint('${_capture(data)} · ${data.frames.length}개 샘플 · ${_ms(data.start)}~${_ms(data.end)}')])),
  ]);
  Widget _cell(String s,{Color? color,bool header=false,TextAlign align=TextAlign.center})=>Padding(padding:const EdgeInsets.symmetric(vertical:10,horizontal:3),child:Text(s,textAlign:align,style:TextStyle(color:color??(header?_muted:Colors.white),fontSize:12,fontWeight:header?FontWeight.w700:FontWeight.w500)));
  Widget _phaseTable(MetricReport report){
    return Table(columnWidths:const {0:FlexColumnWidth(1.65),1:FlexColumnWidth(),2:FlexColumnWidth(),3:FlexColumnWidth()},defaultVerticalAlignment:TableCellVerticalAlignment.middle,border:const TableBorder(horizontalInside:BorderSide(color:Color(0xff303a40))),children:[
      TableRow(children:[_cell('2D 측정 항목',header:true,align:TextAlign.left),for(final p in _phaseKeys)_cell(p,header:true)]),
      for(final key in SwingMetric.values.where((k)=>report.faceOn||!k.displacement))
        TableRow(children:[_cell(key.shortLabel,align:TextAlign.left),for(final p in _phaseKeys)_cell(_value(report.atPhase(p)?.values[key],key,signed:key.displacement),color:_accent)]),
    ]);
  }
  Widget _comparisonTable(MetricReport ref,MetricReport report){
    return Table(defaultVerticalAlignment:TableCellVerticalAlignment.middle,border:const TableBorder(horizontalInside:BorderSide(color:Color(0xff303a40))),children:[
      TableRow(children:[_cell('구간',header:true),_cell('A',header:true,color:_accent),_cell('B',header:true,color:_cyan),_cell('B−A',header:true)]),
      for(var i=0;i<_phaseKeys.length;i++)
        TableRow(children:[
          _cell(_phaseKeys[i],header:true),
          _cell(_value(report.atPhase(_phaseKeys[i])?.values[selected],selected,signed:selected.displacement),color:_accent),
          _cell(_value(ref.atPhase(_phaseKeys[i])?.values[selected],selected,signed:selected.displacement),color:_cyan),
          _cell(_difference(report,ref,_phaseKeys[i]),color:Colors.white),
        ]),
    ]);
  }
  String _difference(MetricReport report,MetricReport ref,String phase){
    final x=report.atPhase(phase)?.values[selected],y=ref.atPhase(phase)?.values[selected];
    return x==null||y==null?'—':_value(y-x,selected,signed:true);
  }
  String _summary(MetricReport r,SwingRecord record){
    final buffer=StringBuffer('Quad-Y Swing Lab · 분석 리포트\n${record.name}\n${_capture(r)} · ${r.frames.length}개 샘플\n');
    final phases=r.alignment;
    if(phases!=null){
      buffer.writeln('백스윙 ${_ms(phases.backswingMs)} / 다운스윙 ${_ms(phases.downswingMs)} / 템포 ${phases.tempo.toStringAsFixed(2)}:1 (사용자 지정 마커)');
    }else{buffer.writeln('P1/P4/P7 마커 부족');}
    if(r.faceOn){for(final key in [SwingMetric.headShift,SwingMetric.hipShift]){buffer.writeln('${key.label} 최대 절대값: ${_value(r.maxDisplacement(key),key)}');}}
    buffer.writeln('항목 | P1 | P4 | P7');
    for(final key in SwingMetric.values.where((k)=>r.faceOn||!k.displacement)){
      buffer.writeln('${key.label} | ${_phaseKeys.map((p)=>_value(r.atPhase(p)?.values[key],key,signed:key.displacement)).join(' | ')}');
    }
    buffer.writeln('이동은 P1 화면상 몸통 길이 대비 %, 각도는 2D 투영각. —는 미검출 또는 확인 미완료. 실제 힘·3D 회전·체중 이동이 아님.');return buffer.toString();
  }
  Future<void> _copy()async{
    final report=a;if(report==null)return;
    final ref=b;
    final buffer=StringBuffer(_summary(report,widget.record));
    if(comparable&&ref!=null&&widget.reference!=null){buffer.writeln('\n--- 비교 B ---');buffer.write(_summary(ref,widget.reference!));}
    await Clipboard.setData(ClipboardData(text:buffer.toString()));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('텍스트 리포트를 복사했습니다.')));
  }
  @override Widget build(BuildContext context){
    final report=a,ref=b;
    final title=comparing?'스윙 데이터 비교':'스윙 분석 리포트';
    if(report==null||report.frames.isEmpty)return Scaffold(appBar:AppBar(title:Text(title)),body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.analytics_outlined,color:_accent,size:46),const SizedBox(height:16),const Text('AI 연속 분석 기록이 필요합니다.',style:TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:8),_hint('선택한 영상의 AI 연속 분석을 먼저 실행하세요.'),const SizedBox(height:16),FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('돌아가기'))]))));
    final aligned=report.alignment;
    final eligible=report.window.length;
    final overlay=comparable?ref:null;
    return Scaffold(
      appBar:AppBar(title:Text(title),actions:[IconButton(tooltip:'리포트 텍스트 복사',onPressed:_copy,icon:const Icon(Icons.content_copy))]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          _name('A',widget.record,report,_accent),
          if(comparing)...[const SizedBox(height:10),if(ref!=null)_name('B',widget.reference!,ref,_cyan) else _hint('B의 AI 연속 분석 기록이 없습니다.')],
          if(aligned==null)...[const SizedBox(height:10),_hint('P1·P4·P7을 실제 영상으로 확인하고 분석 구간 안에 기록해야 구간 비교와 최대 이동이 활성화됩니다.')],
          if(comparing&&ref!=null)...[
            const SizedBox(height:8),
            if(!compatibleReports(report,ref))_hint('두 영상의 촬영 방향·잡이 설정이 같고, 두 기록의 P1/P4/P7 마커가 분석 구간 안에 있어야 비교할 수 있습니다.')
            else CheckboxListTile(contentPadding:EdgeInsets.zero,value:sameSetup,onChanged:(v)=>setState(()=>sameSetup=v==true),title:const Text('같은 카메라 시점·방향·고정 배율로 촬영한 영상입니다.',style:TextStyle(fontSize:13)),controlAffinity:ListTileControlAffinity.leading),
          ],
        ])),
        if(!comparing)...[
          _heading('어드레스 기준 이동'),
          if(report.faceOn)
            Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              _metricCard('머리 최대 이동',_value(report.maxDisplacement(SwingMetric.headShift),SwingMetric.headShift),'코 기준 · P1~P7'),
              const SizedBox(width:8),
              _metricCard('골반 최대 이동',_value(report.maxDisplacement(SwingMetric.hipShift),SwingMetric.hipShift),'고관절 중점 · P1~P7'),
            ])
          else _panel(_hint('좌우 이동량은 정면 영상에서만 제공합니다. 측면 영상은 관절 각도를 확인하세요.')),
          const SizedBox(height:7),
          _hint('최대 절대 이동은 확인된 P1~P7 샘플 중 유효 비율 70% 이상일 때 표시합니다. P1 몸통 길이 대비 값이며 실제 센티미터가 아닙니다.'),
          _heading('스윙 템포'),
          _panel(Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('백스윙 / 다운스윙'),
            _hint(aligned==null?'구간 마커 확인 필요':'${_ms(aligned.backswingMs)} / ${_ms(aligned.downswingMs)} · 사용자 확인 마커'),
          ])),Text(aligned==null?'—':'${aligned.tempo.toStringAsFixed(2)}:1',style:const TextStyle(color:_accent,fontSize:26,fontWeight:FontWeight.w900))])),
        ],
        _heading(comparing?'구간 정렬 그래프':'움직임 변화'),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:6,runSpacing:3,children:[for(final key in SwingMetric.values.where((k)=>report.faceOn||!k.displacement))
            ChoiceChip(label:Text(key.shortLabel,style:const TextStyle(fontSize:12)),selected:selected==key,onSelected:(_)=>setState(()=>selected=key))]),
          const SizedBox(height:14),
          Text(selected.label,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
          _hint(selected.displacement?'화면 오른쪽 +, 왼쪽 − · P1 몸통 길이 대비 %':'화면 평면 투영각 (도)'),
          if(comparing&&!comparable)const Padding(padding:EdgeInsets.only(top:8),child:Text('촬영 조건 확인 전에는 A 데이터만 표시합니다.',style:TextStyle(color:_muted,fontSize:12))),
          const SizedBox(height:12),
          if(report.coverage(selected)==0&& (overlay?.coverage(selected)??0)==0)
            const SizedBox(height:150,child:Center(child:Text('수치화 가능한 관절이 없습니다.',style:TextStyle(color:_muted))))
          else SizedBox(width:double.infinity,height:209,child:CustomPaint(painter:_ReportPlot(report,overlay,selected))),
          Wrap(spacing:16,children:[_legend('A ${report.coverage(selected)}/$eligible',_accent),if(overlay!=null)_legend('B ${overlay.coverage(selected)}/${overlay.window.length}',_cyan)]),
          const SizedBox(height:8),
          _hint(aligned==null?'가로축은 요청한 영상 시간입니다.':'가로축은 P1→P4, P4→P7 각 구간의 상대 진행률입니다. 실제 시간 간격은 템포에서 확인하세요.'),
          _hint('관절 미검출 및 샘플 간격이 큰 구간은 연결하지 않습니다.'),
        ])),
        _heading(comparing?'선택 항목 구간별 차이':'주요 구간별 자세'),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(comparable&&ref!=null)...[
            Text(selected.label,style:const TextStyle(fontWeight:FontWeight.w800)),
            const SizedBox(height:7),
            _comparisonTable(ref,report),
            _hint('B−A는 측정값 차이이며 좋음/나쁨 점수가 아닙니다.'),
          ]else if(comparing)_hint('비교 조건을 확인해야 차이를 표시합니다.')
          else ...[
            _phaseTable(report),
            for(var i=0;i<_phaseKeys.length;i++)_hint('${_phaseKeys[i]} ${_phaseLabels[i]} · ${_ms(report.marks[_phaseKeys[i]])} · ${report.atPhase(_phaseKeys[i])==null?'근접 샘플 없음':'샘플 ${_ms(report.atPhase(_phaseKeys[i])!.timeMs)}'}'),
          ],
          const SizedBox(height:8),
          _hint('—는 분석 불가 또는 확인 미완료. 구간 마커와 가까운 요청 시간의 샘플(최대 80ms 차이)을 사용합니다.'),
        ])),
        if(comparable&&ref!=null&&aligned!=null&&ref.alignment!=null)...[
          _heading('템포 비교'),
          _panel(Column(children:[
            Row(children:[_metricCard('A', '${aligned.tempo.toStringAsFixed(2)}:1','${_ms(aligned.backswingMs)} / ${_ms(aligned.downswingMs)}'),const SizedBox(width:8),_metricCard('B','${ref.alignment!.tempo.toStringAsFixed(2)}:1','${_ms(ref.alignment!.backswingMs)} / ${_ms(ref.alignment!.downswingMs)}')]),
            const SizedBox(height:8),_hint('직접 확인한 영상 구간 마커의 시간 비율입니다.'),
          ])),
        ],
        const SizedBox(height:14),
        _hint('카메라가 움직이거나 영상이 확대·반전되면 이동량과 각도가 달라집니다. 실제 3D 회전, 체중·발 압력, 임팩트 속도 또는 오류 진단이 아닙니다.'),
        const SizedBox(height:12),
        OutlinedButton.icon(onPressed:_copy,icon:const Icon(Icons.content_copy),label:const Text('텍스트 리포트 복사')),
      ])),
    );
  }
}

class _PlotDatum{
  final int time;
  final double? x,y;
  const _PlotDatum(this.time,this.x,this.y);
}
class _ReportPlot extends CustomPainter{
  final MetricReport a;
  final MetricReport? b;
  final SwingMetric key;
  _ReportPlot(this.a,this.b,this.key);
  List<_PlotDatum> _series(MetricReport r)=>r.frames.map((f){
    final x=r.alignment==null?(f.timeMs-r.start)/(r.end-r.start):r.alignment!.progress(f.timeMs);
    return _PlotDatum(f.timeMs,x,f.values[key]);
  }).toList();
  @override void paint(Canvas canvas,Size size){
    const left=43.0,right=8.0,top=12.0,bottom=27.0;
    final w=size.width-left-right,h=size.height-top-bottom;
    if(w<10||h<10)return;
    final A=_series(a),B=b==null?<_PlotDatum>[]:_series(b!);
    final values=[...A,...B].where((s)=>s.x!=null&&s.y!=null).map((s)=>s.y!).toList();
    if(values.isEmpty)return;
    final maxAbs=values.map((v)=>v.abs()).fold<double>(5,(p,v)=>math.max(p,v));
    final limit=key.displacement?(maxAbs/5).ceilToDouble()*5: key==SwingMetric.shouldersTilt||key==SwingMetric.hipsTilt?90.0:180.0;
    final min=key.displacement?-limit:0.0,max=limit;
    final bound=a.alignment==null?1.0:2.0;
    double x(double v)=>left+v/bound*w;
    double y(double v)=>top+(max-v)/(max-min)*h;
    void label(String s,double xx,double yy,{bool center=false}){
      final p=TextPainter(text:TextSpan(text:s,style:const TextStyle(fontSize:10,color:_muted)),textDirection:TextDirection.ltr)..layout();
      p.paint(canvas,Offset((center?xx-p.width/2:xx).clamp(0.0,math.max(0.0,size.width-p.width)).toDouble(),yy));
    }
    final grid=Paint()..color=const Color(0xff344048)..strokeWidth=1;
    for(var i=0;i<=4;i++){
      final yy=top+h*i/4;
      canvas.drawLine(Offset(left,yy),Offset(size.width-right,yy),grid);
      final v=max-(max-min)*i/4;
      label(v.toStringAsFixed(0),0,yy-6);
    }
    if(a.alignment!=null){
      for(var i=0;i<3;i++){
        final xx=x(i.toDouble());canvas.drawLine(Offset(xx,top),Offset(xx,top+h),grid);
        label(_phaseKeys[i],xx,top+h+6,center:true);
      }
    }else{
      label('${(a.start/1000).toStringAsFixed(1)}s',left,top+h+6);
      label('${(a.end/1000).toStringAsFixed(1)}s',size.width-right-24,top+h+6);
    }
    canvas.save();canvas.clipRect(Rect.fromLTWH(left,top,w,h));
    void draw(List<_PlotDatum> points,Color color){
      final p=Paint()..color=color..strokeWidth=2.1..strokeCap=StrokeCap.round;
      Offset? prev;int? prevTime;
      for(final point in points){
        if(point.x==null||point.y==null){prev=null;prevTime=null;continue;}
        final next=Offset(x(point.x!),y(point.y!));
        if(prev!=null&&prevTime!=null&&point.time-prevTime<=160)canvas.drawLine(prev,next,p);
        canvas.drawCircle(next,1.7,p);prev=next;prevTime=point.time;
      }
    }
    draw(A,_accent);if(b!=null)draw(B,_cyan);
    canvas.restore();
  }
  @override bool shouldRepaint(covariant _ReportPlot old)=>old.a!=a||old.b!=b||old.key!=key;
}
