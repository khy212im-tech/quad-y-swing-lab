import 'package:flutter_test/flutter_test.dart';
import 'package:swing_lab/swing_math.dart';
void main(){
 test('2D joint angles',(){expect(interiorAngle(0,1,0,0,1,0),closeTo(90,1e-8));expect(interiorAngle(-1,0,0,0,1,0),closeTo(180,1e-8));expect(interiorAngle(0,0,0,0,1,1),isNull);});
 test('2D line tilt',(){expect(lineTilt(0,0,1,1),closeTo(45,1e-8));expect(lineTilt(0,0,1,0),closeTo(0,1e-8));});
 test('valid and invalid tempo',(){expect(tempoRatio(0,750,1000),closeTo(3,1e-8));expect(tempoRatio(100,100,200),isNull);expect(tempoRatio(null,100,200),isNull);});
}
