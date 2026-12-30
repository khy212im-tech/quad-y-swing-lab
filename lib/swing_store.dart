import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

class SwingRecord {
  final String id, name, filename;
  final int createdMs, durationMs;
  final Map<String,int> phases;
  final Map<String,dynamic> guides;
  final Map<String,dynamic> sequence;
  final Map<String,dynamic> trace;
  SwingRecord({required this.id,required this.name,required this.filename,required this.createdMs,required this.durationMs,Map<String,int>? phases,Map<String,dynamic>? guides,Map<String,dynamic>? sequence,Map<String,dynamic>? trace}):phases=phases??{},guides=guides??{},sequence=sequence??{},trace=trace??{};
  factory SwingRecord.fromJson(Map<String,dynamic> j)=>SwingRecord(id:j['id'] as String,name:j['name'] as String,filename:j['filename'] as String,createdMs:j['createdMs'] as int,durationMs:j['durationMs'] as int,phases:Map<String,int>.from(j['phases']??{}),guides:Map<String,dynamic>.from(j['guides']??{}),sequence:Map<String,dynamic>.from(j['sequence']??{}),trace:Map<String,dynamic>.from(j['trace']??{}));
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'filename':filename,'createdMs':createdMs,'durationMs':durationMs,'phases':phases,'guides':guides,'sequence':sequence,'trace':trace};
}

class SwingStore {
  late final Directory directory;
  final List<SwingRecord> records=[];
  Future<void> _saveQueue=Future.value();
  File file(SwingRecord r)=>File('${directory.path}/${r.filename}');
  File get _index=>File('${directory.path}/index.json');
  Future<void> init() async {
    directory=Directory('${(await getApplicationDocumentsDirectory()).path}/quad_y_swings');
    await directory.create(recursive:true);
    if(await _index.exists()) {
      final list=jsonDecode(await _index.readAsString()) as List;
      for(final entry in list) {
        final r=SwingRecord.fromJson(Map<String,dynamic>.from(entry as Map));
        if(await file(r).exists()) records.add(r);
      }
      records.sort((a,b)=>b.createdMs.compareTo(a.createdMs));
    }
  }
  Future<void> save() {
    final json=jsonEncode(records.map((r)=>r.toJson()).toList());
    _saveQueue=_saveQueue.catchError((Object _){}).then((_)async{
      final tmp=File('${_index.path}.tmp');
      await tmp.writeAsString(json,flush:true);
      await tmp.rename(_index.path);
    });
    return _saveQueue;
  }
  Future<SwingRecord> add(XFile original) async {
    final now=DateTime.now().millisecondsSinceEpoch;
    final id='${now}_${Random.secure().nextInt(1<<30)}';
    final suffix=original.name.contains('.')?original.name.split('.').last.toLowerCase():'mp4';
    final ext=RegExp(r'^[a-z0-9]{1,6}$').hasMatch(suffix)?suffix:'mp4';
    final target=File('${directory.path}/$id.$ext');
    VideoPlayerController? probe;
    try {
      await File(original.path).copy(target.path);
      if(await target.length()==0)throw StateError('비어 있는 영상입니다.');
      probe=VideoPlayerController.file(target);
      await probe.initialize();
      final duration=probe.value.duration.inMilliseconds;
      if(duration<=0)throw StateError('재생할 수 있는 영상이 아닙니다.');
      final name=original.name.isEmpty?'스윙 $now':original.name;
      final r=SwingRecord(id:id,name:name,filename:'$id.$ext',createdMs:now,durationMs:duration);
      records.insert(0,r);
      try{await save();}catch(_){records.remove(r);rethrow;}
      return r;
    } catch (_) { if(await target.exists())await target.delete();rethrow; }
    finally { await probe?.dispose(); }
  }
  Future<void> remove(SwingRecord r)async{
    final f=file(r);if(await f.exists())await f.delete();
    records.removeWhere((item)=>item.id==r.id);await save();
  }
}
