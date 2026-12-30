import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'swing_math.dart';

const confidenceFloor=0.5;
class PoseFrame {
  final Uint8List jpeg;
  final Size size;
  final Pose? pose;
  final int timeMs;
  PoseFrame(this.jpeg,this.size,this.pose,this.timeMs);
  PoseLandmark? landmark(PoseLandmarkType type){final p=pose?.landmarks[type];return p!=null&&p.likelihood>=confidenceFloor?p:null;}
  int get count=>pose?.landmarks.values.where((p)=>p.likelihood>=confidenceFloor).length??0;
  double? angle(PoseLandmarkType a,PoseLandmarkType b,PoseLandmarkType c){final p=landmark(a),q=landmark(b),r=landmark(c);if(p==null||q==null||r==null)return null;return interiorAngle(p.x,p.y,q.x,q.y,r.x,r.y);}
  double? tilt(PoseLandmarkType a,PoseLandmarkType b){final p=landmark(a),q=landmark(b);if(p==null||q==null)return null;return lineTilt(p.x,p.y,q.x,q.y);}
}
Future<Uint8List> extractFrameJpeg(File video,int timeMs) async {
  final bytes=await const MethodChannel('quad_y/swing_frame').invokeMethod<Uint8List>('extractFrame',{'path':video.path,'timeMs':timeMs});
  if(bytes==null||bytes.isEmpty)throw StateError('선택한 프레임을 추출하지 못했습니다.');
  return bytes;
}
Future<PoseFrame> analyzePose(File video,int timeMs,{PoseDetector? sharedDetector}) async {
  final bytes=await extractFrameJpeg(video,timeMs);
  final folder=await getTemporaryDirectory();
  final file=File('${folder.path}/pose_${DateTime.now().microsecondsSinceEpoch}.jpg');
  final detector=sharedDetector??PoseDetector(options:PoseDetectorOptions(mode:PoseDetectionMode.single,model:PoseDetectionModel.base));
  try{
    await file.writeAsBytes(bytes,flush:true);
    final codec=await ui.instantiateImageCodec(bytes);final frame=await codec.getNextFrame();
    final size=Size(frame.image.width.toDouble(),frame.image.height.toDouble());frame.image.dispose();codec.dispose();
    final poses=await detector.processImage(InputImage.fromFilePath(file.path));
    return PoseFrame(bytes,size,poses.isEmpty?null:poses.first,timeMs);
  }finally{if(sharedDetector==null)await detector.close();if(await file.exists())await file.delete();}
}
const poseConnections=<List<PoseLandmarkType>>[
 [PoseLandmarkType.leftShoulder,PoseLandmarkType.rightShoulder],
 [PoseLandmarkType.leftShoulder,PoseLandmarkType.leftElbow],[PoseLandmarkType.leftElbow,PoseLandmarkType.leftWrist],
 [PoseLandmarkType.rightShoulder,PoseLandmarkType.rightElbow],[PoseLandmarkType.rightElbow,PoseLandmarkType.rightWrist],
 [PoseLandmarkType.leftShoulder,PoseLandmarkType.leftHip],[PoseLandmarkType.rightShoulder,PoseLandmarkType.rightHip],
 [PoseLandmarkType.leftHip,PoseLandmarkType.rightHip],
 [PoseLandmarkType.leftHip,PoseLandmarkType.leftKnee],[PoseLandmarkType.leftKnee,PoseLandmarkType.leftAnkle],
 [PoseLandmarkType.rightHip,PoseLandmarkType.rightKnee],[PoseLandmarkType.rightKnee,PoseLandmarkType.rightAnkle],
 [PoseLandmarkType.leftAnkle,PoseLandmarkType.leftHeel],[PoseLandmarkType.leftHeel,PoseLandmarkType.leftFootIndex],
 [PoseLandmarkType.rightAnkle,PoseLandmarkType.rightHeel],[PoseLandmarkType.rightHeel,PoseLandmarkType.rightFootIndex]
];
class PosePainter extends CustomPainter {
  final PoseFrame result;
  PosePainter(this.result);
  @override void paint(Canvas c,Size size){
    Offset at(PoseLandmark p)=>Offset(p.x/result.size.width*size.width,p.y/result.size.height*size.height);
    final line=Paint()..color=const Color(0xffb9f34d)..strokeWidth=2.5..strokeCap=StrokeCap.round;
    final dot=Paint()..color=const Color(0xff70d9ee);
    for(final edge in poseConnections){final a=result.landmark(edge[0]),b=result.landmark(edge[1]);if(a!=null&&b!=null)c.drawLine(at(a),at(b),line);}
    if(result.pose!=null)for(final p in result.pose!.landmarks.values){if(p.likelihood>=confidenceFloor)c.drawCircle(at(p),3,dot);}
  }
  @override bool shouldRepaint(covariant PosePainter old)=>old.result!=result;
}
