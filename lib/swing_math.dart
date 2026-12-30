import 'dart:math' as math;

/// Image-plane calculations, not 3D rotation or biomechanics.
double? interiorAngle(double ax,double ay,double bx,double by,double cx,double cy) {
  final ux=ax-bx, uy=ay-by, vx=cx-bx, vy=cy-by;
  final denominator=math.sqrt(ux*ux+uy*uy)*math.sqrt(vx*vx+vy*vy);
  if (!denominator.isFinite || denominator<=1e-9) return null;
  return math.acos(((ux*vx+uy*vy)/denominator).clamp(-1.0,1.0))*180/math.pi;
}
double? lineTilt(double ax,double ay,double bx,double by) {
  final dx=(bx-ax).abs(),dy=(by-ay).abs();
  if (dx*dx+dy*dy<=1e-9) return null;
  return math.atan2(dy,dx)*180/math.pi;
}
double? tempoRatio(int? start,int? top,int? impact) {
  if(start==null || top==null || impact==null || start<0 || top<=start || impact<=top) return null;
  return (top-start)/(impact-top);
}
