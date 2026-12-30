import 'swing_metrics.dart';

enum CoachFocus { head, hip, tempo, elbow, knee }

extension CoachFocusInfo on CoachFocus {
  String get label=>switch(this){
    CoachFocus.head=>'머리 안정성',CoachFocus.hip=>'골반 좌우 이동',CoachFocus.tempo=>'스윙 템포',
    CoachFocus.elbow=>'탑의 리드 팔꿈치',CoachFocus.knee=>'어드레스 리드 무릎',
  };
  String get unit=>switch(this){CoachFocus.head||CoachFocus.hip=>'%',CoachFocus.tempo=>':1',_=>'°'};
  bool get upperLimit=>this==CoachFocus.head||this==CoachFocus.hip;
  String get definition=>switch(this){
    CoachFocus.head=>'P1~P7 코 기준 최대 절대 좌우 이동 · P1 화면상 몸통 길이 대비 %',
    CoachFocus.hip=>'P1~P7 양쪽 고관절 중점 최대 절대 좌우 이동 · P1 화면상 몸통 길이 대비 %',
    CoachFocus.tempo=>'사용자가 확인한 P1→P4 시간 / P4→P7 시간',
    CoachFocus.elbow=>'P4 근처 관절 샘플의 리드 팔꿈치 2D 각도',
    CoachFocus.knee=>'P1 근처 관절 샘플의 리드 무릎 2D 각도',
  };
  bool validTarget(double value){
    if(!value.isFinite||value<0)return false;
    if(this==CoachFocus.tempo)return value>0&&value<=1000;
    if(!upperLimit)return value<=180;
    return value<=10000;
  }
  String format(double value)=>'${value.toStringAsFixed(this==CoachFocus.tempo?2:1)}$unit';
}

/// These are lesson links from the owner's existing content.json, not inferred
/// diagnoses. Recommendation topic follows the selected measurement or goal.
class CoachLesson{
  final String title,url,description;
  final List<String> drill;
  const CoachLesson(this.title,this.url,this.description,this.drill);
}

const coachLessons=<CoachFocus,CoachLesson>{
  CoachFocus.head:CoachLesson('머리 고정, 얼음처럼 굳히는 게 아니다','https://www.youtube.com/shorts/S9r1o_HLi7M','머리 움직임의 정도를 영상으로 확인할 때 참고하는 레슨입니다. 머리를 억지로 고정하라는 뜻은 아닙니다.',[
    '정면에서 전신이 보이게 촬영하고 P1과 P4를 확인하세요.',
    '공 없이 편안한 속도의 하프 스윙을 하며 균형을 점검하세요.',
    '같은 카메라 위치에서 다시 촬영해 머리 이동량을 비교하세요.'
  ]),
  CoachFocus.hip:CoachLesson('백스윙 스웨이 교정과 오른발 압력','https://youtu.be/8DTlzjQbIGA','화면상의 골반 좌우 이동을 살펴볼 때 참고하세요. 발 압력이나 체중 분포를 앱이 측정한 것은 아닙니다.',[
    '정면 영상에서 어드레스의 골반 위치를 기준으로 표시하세요.',
    '골반을 억지로 고정하지 않고 편안한 회전과 균형을 느껴 보세요.',
    '동일한 스탠스와 카메라 위치에서 새 스윙을 촬영하세요.'
  ]),
  CoachFocus.tempo:CoachLesson('필드만 가면 급해진다면? 템포 3:1','https://www.youtube.com/shorts/whxTlFpHdbs','리듬을 확인하는 레슨입니다. 3:1은 연습 예시이며, 개인의 목표 비율을 직접 설정하세요.',[
    '어드레스, 백스윙 탑, 실제 임팩트 마커를 영상에서 확인하세요.',
    '편안한 속도로 리듬을 세며 일정한 전환을 연습하세요.',
    '같은 클럽과 스윙 크기로 다시 촬영해 개인 목표 비율과 비교하세요.'
  ]),
  CoachFocus.elbow:CoachLesson('숏아이언 방향이 들쭉날쭉하다면 3/4 스윙','https://www.youtube.com/shorts/I5uI5bHkRHc','스윙 크기와 탑을 점검할 때 참고할 레슨입니다. 팔꿈치 투영각 하나만으로 궤도나 타점을 판단할 수 없습니다.',[
    'P4에서 리드 팔의 모습을 확인하고 본인 기준 각도를 정하세요.',
    '무리하게 팔을 펴거나 관절을 고정하지 말고 편안한 3/4 스윙을 해 보세요.',
    '동일한 클럽과 촬영 방향에서 P4의 팔꿈치 각도를 다시 확인하세요.'
  ]),
  CoachFocus.knee:CoachLesson('어드레스 셋업 4단계','https://www.youtube.com/shorts/zcfortjo94o','준비 자세를 확인하기 위한 레슨입니다. 무릎 각도는 촬영 방향과 신체 특성에 따라 달라집니다.',[
    'P1에서 자연스러운 무릎 굽힘과 균형을 확인하세요.',
    '편안한 어드레스를 반복하고 같은 위치에서 다시 촬영하세요.',
    '본인이 정한 셋업 목표와 리드 무릎의 2D 각도를 비교하세요.'
  ]),
};

class CoachMeasurement{
  final String recordId;
  final int recordedMs;
  final bool faceOn,rightHanded;
  final double value;
  const CoachMeasurement(this.recordId,this.recordedMs,this.faceOn,this.rightHanded,this.value);
  bool sameView(CoachMeasurement other)=>faceOn==other.faceOn&&rightHanded==other.rightHanded;
  factory CoachMeasurement.fromJson(Map<String,dynamic> json){
    final value=(json['value'] as num).toDouble();
    if(!value.isFinite||value<0)throw const FormatException('Invalid measurement');
    return CoachMeasurement(json['recordId'] as String,json['recordedMs'] as int,json['faceOn'] as bool,json['rightHanded'] as bool,value);
  }
  Map<String,dynamic> toJson()=>{'recordId':recordId,'recordedMs':recordedMs,'faceOn':faceOn,'rightHanded':rightHanded,'value':value};
}

/// No diagnostic categories or generic ideal-angle thresholds. Use actual
/// report coverage and applied markers; no automatic P7 contact inference.
CoachMeasurement? coachMeasurement({
  required CoachFocus focus,required MetricReport report,required String recordId,required int recordedMs,
}){
  final phase=report.alignment;
  if(phase==null||(focus.upperLimit&&!report.faceOn))return null;
  final double? value;
  switch(focus){
    case CoachFocus.head:value=report.maxDisplacement(SwingMetric.headShift);
    case CoachFocus.hip:value=report.maxDisplacement(SwingMetric.hipShift);
    case CoachFocus.tempo:value=phase.tempo;
    case CoachFocus.elbow:value=report.atPhase('P4')?.values[SwingMetric.leadElbow];
    case CoachFocus.knee:value=report.atPhase('P1')?.values[SwingMetric.leadKnee];
  }
  if(value==null||!focus.validTarget(value))return null;
  return CoachMeasurement(recordId,recordedMs,report.faceOn,report.rightHanded,value);
}

class PracticeEntry{
  final CoachMeasurement measurement;
  final int loggedMs;
  final bool practiced;
  const PracticeEntry(this.measurement,this.loggedMs,this.practiced);
  factory PracticeEntry.fromJson(Map<String,dynamic> json)=>PracticeEntry(
    CoachMeasurement.fromJson(Map<String,dynamic>.from(json['measurement'] as Map)),json['loggedMs'] as int,json['practiced'] as bool);
  Map<String,dynamic> toJson()=>{'measurement':measurement.toJson(),'loggedMs':loggedMs,'practiced':practiced};
}

class PracticeGoal{
  final String id;
  final CoachFocus focus;
  final CoachMeasurement baseline;
  final double target,tolerance;
  final int createdMs;
  final List<PracticeEntry> entries;
  PracticeGoal({
    required this.id,required this.focus,required this.baseline,required this.target,required this.tolerance,required this.createdMs,List<PracticeEntry> entries=const [],
  }):entries=List.unmodifiable(entries){
    if(!isValidTarget(focus,target,tolerance)||!focus.validTarget(baseline.value)||focus.upperLimit&&!baseline.faceOn)throw const FormatException('Invalid personal goal');
  }
  static bool isValidTarget(CoachFocus focus,double target,double tolerance)=>
    focus.validTarget(target)&&tolerance.isFinite&&tolerance>=0&&(focus.upperLimit?tolerance==0:focus.validTarget(tolerance)&&tolerance>0);

  bool reached(double value)=>focus.upperLimit?value<=target:(value-target).abs()<=tolerance;
  double gap(double value)=>focus.upperLimit?(value-target).clamp(0.0,double.infinity).toDouble():((value-target).abs()-tolerance).clamp(0.0,double.infinity).toDouble();
  String get targetText=>focus.upperLimit?'${focus.format(target)} 이하':'${focus.format(target)} ± ${focus.format(tolerance)}';
  bool canLog(CoachMeasurement measurement,{required bool sameSetup})=>
    sameSetup&&focus.validTarget(measurement.value)&&baseline.sameView(measurement)&&
    baseline.recordId!=measurement.recordId&& !entries.any((e)=>e.measurement.recordId==measurement.recordId);
  PracticeGoal add(PracticeEntry entry,{required bool sameSetup}){
    if(!canLog(entry.measurement,sameSetup:sameSetup))throw StateError('Incompatible or duplicate record');
    return PracticeGoal(id:id,focus:focus,baseline:baseline,target:target,tolerance:tolerance,createdMs:createdMs,entries:[...entries,entry]);
  }
  factory PracticeGoal.fromJson(Map<String,dynamic> json)=>PracticeGoal(
    id:json['id'] as String,focus:CoachFocus.values.byName(json['focus'] as String),
    baseline:CoachMeasurement.fromJson(Map<String,dynamic>.from(json['baseline'] as Map)),
    target:(json['target'] as num).toDouble(),tolerance:(json['tolerance'] as num).toDouble(),
    createdMs:json['createdMs'] as int,entries:(json['entries'] as List).map((e)=>PracticeEntry.fromJson(Map<String,dynamic>.from(e as Map))).toList());
  Map<String,dynamic> toJson()=>{'id':id,'focus':focus.name,'baseline':baseline.toJson(),'target':target,'tolerance':tolerance,'createdMs':createdMs,'entries':entries.map((e)=>e.toJson()).toList()};
}
