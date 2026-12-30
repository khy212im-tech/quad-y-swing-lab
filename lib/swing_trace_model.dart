import 'dart:math' as math;
import 'dart:typed_data';

/// All coordinates are normalized to the extracted, oriented image, not world units.
enum TraceTarget { club, ball }
enum TraceOrigin { manual, candidate, missing }

class TracePoint {
  final int timeMs;
  final double? x, y;
  final TraceOrigin origin;
  const TracePoint(this.timeMs, this.x, this.y, this.origin);
  bool get visible => origin != TraceOrigin.missing && x != null && y != null;
  factory TracePoint.missing(int timeMs) => TracePoint(timeMs, null, null, TraceOrigin.missing);
  factory TracePoint.fromJson(Map<String, dynamic> j) {
    final t = j['timeMs'] as int;
    final origin = TraceOrigin.values.byName(j['origin'] as String);
    if (origin == TraceOrigin.missing) return TracePoint.missing(t);
    final x = (j['x'] as num).toDouble(), y = (j['y'] as num).toDouble();
    if (!x.isFinite || !y.isFinite || x < 0 || x > 1 || y < 0 || y > 1) {
      throw const FormatException('Invalid trace position');
    }
    return TracePoint(t, x, y, origin);
  }
  Map<String, dynamic> toJson() => {'timeMs':timeMs, 'x':x, 'y':y, 'origin':origin.name};
}

class SwingTrace {
  static const maxPoints = 600;
  final Map<TraceTarget, List<TracePoint>> tracks;
  SwingTrace() : tracks = {for (final t in TraceTarget.values) t: []};
  factory SwingTrace.fromJson(Map<String, dynamic> json, int durationMs) {
    final result = SwingTrace();
    if (json['version'] != 1) return result;
    for (final target in TraceTarget.values) {
      final raw = json[target.name];
      if (raw is! List) continue;
      for (final item in raw.take(maxPoints)) {
        try {
          final p = TracePoint.fromJson(Map<String, dynamic>.from(item as Map));
          if (p.timeMs >= 0 && p.timeMs < durationMs) result.put(target, p);
        } catch (_) { /* Skip malformed legacy or partial records. */ }
      }
    }
    return result;
  }
  List<TracePoint> points(TraceTarget target) => List.unmodifiable(tracks[target]!);
  TracePoint? at(TraceTarget target, int ms) {
    for (final p in tracks[target]!) { if (p.timeMs == ms) return p; }
    return null;
  }
  bool put(TraceTarget target, TracePoint p) {
    final list = tracks[target]!;
    final i = list.indexWhere((q) => q.timeMs == p.timeMs);
    if (i >= 0) { list[i] = p; return true; }
    if (list.length >= maxPoints) return false;
    list.add(p); list.sort((a,b) => a.timeMs.compareTo(b.timeMs)); return true;
  }
  void clear(TraceTarget target) => tracks[target]!.clear();
  void remove(TraceTarget target, int ms) => tracks[target]!.removeWhere((p) => p.timeMs == ms);
  Map<String, dynamic> toJson() => {'version':1, for(final t in TraceTarget.values) t.name:tracks[t]!.map((p)=>p.toJson()).toList()};
}

/// Connect only nearby requested sample times, never across explicit missing points.
bool canConnect(TracePoint a, TracePoint b) => a.visible && b.visible && b.timeMs > a.timeMs && b.timeMs-a.timeMs <= 160;

List<int> traceTimes(int start, int endExclusive, int stepMs, {int limit = 60}) {
  if (stepMs <= 0 || limit <= 0) return [];
  return [for(var t = start+stepMs; t < endExclusive && (t-start)~/stepMs <= limit; t += stepMs) t];
}

/// A small RGB template with fixed offsets. The source template is never updated
/// automatically: drift is worse than stopping and requesting a new seed.
class PixelFrame {
  final int width, height;
  final Uint8List rgba;
  const PixelFrame(this.width,this.height,this.rgba);
  bool get valid => width > 0 && height > 0 && rgba.length == width*height*4;
  int index(int x,int y) => (y*width+x)*4;
}
class TraceTemplate {
  final int width, height, radius;
  final List<int> dx, dy, rgb;
  const TraceTemplate(this.width,this.height,this.radius,this.dx,this.dy,this.rgb);
}
TraceTemplate? makeTraceTemplate(PixelFrame frame,double nx,double ny,int radius) {
  if (!frame.valid || !nx.isFinite || !ny.isFinite || nx < 0 || nx > 1 || ny < 0 || ny > 1 || radius < 3 || radius > 24) return null;
  final cx=(nx*(frame.width-1)).round(), cy=(ny*(frame.height-1)).round();
  if(cx-radius<0 || cy-radius<0 || cx+radius>=frame.width || cy+radius>=frame.height) return null;
  final dx=<int>[],dy=<int>[],rgb=<int>[];
  final mins=[255,255,255],maxs=[0,0,0];
  // 7x7 sampling grid incl. center and borders, supports small objects.
  for(var j=-3;j<=3;j++) {
    for(var i=-3;i<=3;i++) {
      final x=(i*radius/3).round(),y=(j*radius/3).round(),idx=frame.index(cx+x,cy+y);
      dx.add(x);dy.add(y);
      for(var c=0;c<3;c++) {final v=frame.rgba[idx+c];rgb.add(v);mins[c]=math.min(mins[c],v);maxs[c]=math.max(maxs[c],v);}
    }
  }
  if(List.generate(3,(i)=>maxs[i]-mins[i]).reduce(math.max)<40) return null;
  return TraceTemplate(frame.width,frame.height,radius,dx,dy,rgb);
}
class TraceMatchRequest {
  final PixelFrame frame;
  final TraceTemplate template;
  final double x,y;
  final int searchRadius;
  const TraceMatchRequest(this.frame,this.template,this.x,this.y,this.searchRadius);
}
class TraceMatch {
  final double? x,y;
  final String reason;
  const TraceMatch(this.x,this.y,this.reason);
  bool get found => x != null && y != null;
}

/// Conservative local image matching, not a trained golf-object detector.
/// Searches the full integer-pixel neighborhood and rejects competing matches.
TraceMatch matchTrace(TraceMatchRequest request) {
  final f=request.frame,t=request.template,r=t.radius;
  if(!f.valid || f.width!=t.width || f.height!=t.height) return const TraceMatch(null,null,'영상 크기가 변경되었습니다.');
  if(!request.x.isFinite || !request.y.isFinite || request.x<0 || request.x>1 || request.y<0 || request.y>1) return const TraceMatch(null,null,'시작 위치가 유효하지 않습니다.');
  final cx=(request.x*(f.width-1)).round(),cy=(request.y*(f.height-1)).round(),s=request.searchRadius.clamp(1,130).toInt();
  final left=math.max(r,cx-s),right=math.min(f.width-1-r,cx+s),top=math.max(r,cy-s),bottom=math.min(f.height-1-r,cy+s);
  if(left>right||top>bottom) return const TraceMatch(null,null,'화면 경계에서 추적을 멈췄습니다.');
  int score(int x,int y) {
    var total=0;
    for(var i=0;i<t.dx.length;i++) {
      final o=f.index(x+t.dx[i],y+t.dy[i]), k=i*3;
      total+=(f.rgba[o]-t.rgb[k]).abs()+(f.rgba[o+1]-t.rgb[k+1]).abs()+(f.rgba[o+2]-t.rgb[k+2]).abs();
    }
    return total;
  }
  final w=right-left+1,h=bottom-top+1, scores=Int32List(w*h);
  var best=1<<30,bx=left,by=top;
  for(var y=top;y<=bottom;y++) {
    for(var x=left;x<=right;x++) {
      final v=score(x,y);scores[(y-top)*w+x-left]=v;
      if(v<best){best=v;bx=x;by=y;}
    }
  }
  final channels=t.rgb.length;
  if(best/channels>25) return const TraceMatch(null,null,'영상 패턴이 달라졌거나 물체가 보이지 않습니다.');
  var second=1<<30;
  // A distinct competing patch must be outside the seed neighborhood.
  final separation=math.max(4,r);
  for(var y=top;y<=bottom;y++) {
    for(var x=left;x<=right;x++) {
      if((x-bx).abs()<=separation && (y-by).abs()<=separation)continue;
      second=math.min(second,scores[(y-top)*w+x-left]);
    }
  }
  if((second-best)/channels<5) return const TraceMatch(null,null,'비슷한 후보가 여러 개라 위치를 확정할 수 없습니다.');
  if((bx-cx).abs()>=s-1 || (by-cy).abs()>=s-1) return const TraceMatch(null,null,'탐색 범위 경계에 도달했습니다.');
  return TraceMatch(bx/(f.width-1),by/(f.height-1),'후보');
}
