import 'dart:convert';
import 'dart:io';
import 'swing_coach_model.dart';

/// A separate device-local file. Goal snapshots intentionally contain no
/// images, paths, names, account or contact information.
class CoachStore{
  final Directory directory;
  CoachStore(this.directory);
  File get file=>File('${directory.path}/coach_goals.json');
  Future<List<PracticeGoal>> load()async{
    if(!await file.exists())return [];
    final data=jsonDecode(await file.readAsString());
    if(data is! Map||data['version']!=1||data['goals'] is! List)throw const FormatException('Invalid coach file');
    return (data['goals'] as List).map((g)=>PracticeGoal.fromJson(Map<String,dynamic>.from(g as Map))).toList();
  }
  Future<void> save(List<PracticeGoal> goals)async{
    await directory.create(recursive:true);
    final temp=File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode({'version':1,'goals':goals.map((g)=>g.toJson()).toList()}),flush:true);
    await temp.rename(file.path);
  }
}
