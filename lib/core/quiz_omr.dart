import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'lecture_plan.dart';

/// قراءة تظليل فقاعات ورقة الكوز من صورة (15، وحُسّنت في 17).
///
/// بلا خدمة خارجية ودون إنترنت: فك الصورة بحزمة image (جديدة ومبررة:
/// لا توجد في المشروع حزمة فك/معالجة صور، وبدونها يستحيل قراءة
/// التظليل)، ثم كود Dart نقي: عتبة Otsu، مكوّنات متصلة لالتقاط
/// علامات الزوايا الأربع، تحويل منظوري (Homography) من إحداثيات
/// الورقة إلى الصورة، وقياس امتلاء كل فقاعة مقارنة بخلفيتها.
///
/// المرحلة 17 (تشخيص صورة ورقة فعلية): العلامتان السفليتان اندمجتا
/// مع حدود خلايا الصف الأخير في مكوّن أسود واحد عريض فرفضهما كشف
/// المكوّنات المتصلة، رغم أن العلامتين العلويتين كانتا سليمتين.
/// الحل: بحث كثافة (نافذة منزلقة بصورة تكاملية) في مناطق الزوايا
/// يجد المربع المصمت حتى لو التصق بحدود أو قُصّ جزئياً، وبه وُجدت
/// العلامات الأربع في الصورة الفعلية وقُرئت فقاعاتها العشر كلها
/// صحيحة بمحاكاة خارجية. كشف المكوّنات باقٍ احتياطاً.
///
/// حدود صريحة: القراءة تقديرية وتتأثر بالإضاءة والظل والميلان وجودة
/// الطباعة وقلم التظليل، لذلك شاشة المراجعة قبل الحفظ إلزامية في
/// الواجهة، والفقاعات الملتبسة تُعلَّم لتصحيحها بلمسة.

class OmrRow {
  /// الفقاعة المختارة أو null (بلا إجابة/ملتبسة).
  final int? chosen;

  /// درجة امتلاء كل فقاعة (أعلى = أغمق من الخلفية).
  final List<double> scores;

  /// true عندما لا تحسم القراءة: تظليل خفيف أو أكثر من فقاعة.
  final bool ambiguous;

  const OmrRow(this.chosen, this.scores, this.ambiguous);
}

class OmrResult {
  final bool markersFound;
  final List<OmrRow> rows;
  final String? error;
  const OmrResult(this.markersFound, this.rows, [this.error]);
}

/// يفك صورة (JPEG/PNG) إلى رمادي بعرض أقصى 1200، أو null عند الفشل.
({Uint8List gray, int w, int h})? decodeToGray(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var im = img.bakeOrientation(decoded);
  if (im.width > 1200) {
    im = img.copyResize(im, width: 1200);
  }
  final gray = Uint8List(im.width * im.height);
  var i = 0;
  for (final px in im) {
    gray[i++] =
        ((px.r.toInt() * 299 + px.g.toInt() * 587 + px.b.toInt() * 114) ~/
                1000)
            .clamp(0, 255);
  }
  return (gray: gray, w: im.width, h: im.height);
}

int _otsu(Uint8List gray) {
  final hist = List<int>.filled(256, 0);
  for (final v in gray) {
    hist[v]++;
  }
  final total = gray.length;
  var sum = 0.0;
  for (var i = 0; i < 256; i++) {
    sum += i * hist[i];
  }
  var sumB = 0.0;
  var wB = 0;
  var best = -1.0;
  var threshold = 160;
  for (var i = 0; i < 256; i++) {
    wB += hist[i];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += i * hist[i];
    final mB = sumB / wB;
    final mF = (sum - sumB) / wF;
    final between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      threshold = i;
    }
  }
  return threshold.clamp(60, 220);
}

class _Blob {
  int area = 0;
  int minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
  double sumX = 0, sumY = 0;
  double get cx => sumX / area;
  double get cy => sumY / area;
  int get bw => maxX - minX + 1;
  int get bh => maxY - minY + 1;
  double get fill => area / (bw * bh);
}

List<_Blob> _darkBlobs(Uint8List gray, int w, int h, int threshold) {
  final seen = Uint8List(w * h);
  final blobs = <_Blob>[];
  final stack = <int>[];
  for (var start = 0; start < w * h; start++) {
    if (seen[start] == 1 || gray[start] > threshold) continue;
    final blob = _Blob();
    stack
      ..clear()
      ..add(start);
    seen[start] = 1;
    while (stack.isNotEmpty) {
      final idx = stack.removeLast();
      final x = idx % w;
      final y = idx ~/ w;
      blob.area++;
      blob.sumX += x;
      blob.sumY += y;
      if (x < blob.minX) blob.minX = x;
      if (x > blob.maxX) blob.maxX = x;
      if (y < blob.minY) blob.minY = y;
      if (y > blob.maxY) blob.maxY = y;
      // جيران أربعة
      if (x > 0) _push(gray, seen, stack, idx - 1, threshold);
      if (x < w - 1) _push(gray, seen, stack, idx + 1, threshold);
      if (y > 0) _push(gray, seen, stack, idx - w, threshold);
      if (y < h - 1) _push(gray, seen, stack, idx + w, threshold);
    }
    if (blob.area >= 12) blobs.add(blob);
  }
  return blobs;
}

void _push(Uint8List gray, Uint8List seen, List<int> stack, int idx,
    int threshold) {
  if (seen[idx] == 0 && gray[idx] <= threshold) {
    seen[idx] = 1;
    stack.add(idx);
  }
}

/// يلتقط علامات الزوايا الأربع ببحث كثافة في مناطق الزوايا (17):
/// نافذة مربعة بحجم العلامة المتوقع تنزلق في ركن الصورة، وأكبر
/// نافذة شبه ممتلئة بالسواد هي العلامة. يتحمل اندماج العلامة مع
/// حدود الخلايا وقصّها الجزئي، بخلاف المكوّنات المتصلة.
/// يرجع مراكزها بترتيب: أعلى-يسار، أعلى-يمين، أسفل-يمين، أسفل-يسار.
List<(double, double)>? findCornerMarkers(Uint8List gray, int w, int h) {
  final byDensity = _markersByDensity(gray, w, h);
  if (byDensity != null) return byDensity;
  return _markersByBlobs(gray, w, h);
}

List<(double, double)>? _markersByDensity(Uint8List gray, int w, int h) {
  // عتبتان: Otsu، وأفتح منها للطباعة الباهتة أو الظل الخفيف.
  for (final threshold in <int>[_otsu(gray), 210]) {
    // صورة تكاملية للبكسلات الداكنة.
    final integ = List<int>.filled((w + 1) * (h + 1), 0);
    for (var y = 0; y < h; y++) {
      var rowSum = 0;
      for (var x = 0; x < w; x++) {
        if (gray[y * w + x] <= threshold) rowSum++;
        integ[(y + 1) * (w + 1) + x + 1] =
            integ[y * (w + 1) + x + 1] + rowSum;
      }
    }
    int rectDark(int x, int y, int s) =>
        integ[(y + s) * (w + 1) + x + s] -
        integ[y * (w + 1) + x + s] -
        integ[(y + s) * (w + 1) + x] +
        integ[y * (w + 1) + x];

    // حجم العلامة المتوقع: 16 نقطة من عرض ورقة 297.6، والورقة تملأ
    // معظم عرض الصورة عادة، فنبحث في مجال حول 5% من العرض.
    final minS = max(14, (w * 0.038).round());
    final maxS = max(minS + 4, (w * 0.068).round());
    final step = max(2, w ~/ 500);
    // مناطق البحث: أركان الصورة (العلامة داخل الورقة بهامش، والورقة
    // قد لا تملأ الإطار تماماً، فالمنطقة واسعة باعتدال).
    final regions = <(int, int, int, int)>[
      (0, 0, (w * 0.34).round(), (h * 0.34).round()),
      ((w * 0.66).round(), 0, w, (h * 0.34).round()),
      ((w * 0.66).round(), (h * 0.66).round(), w, h),
      (0, (h * 0.66).round(), (w * 0.34).round(), h),
    ];
    final centers = <(double, double)>[];
    var ok = true;
    for (final (x0, y0, x1, y1) in regions) {
      // أفضل امتلاء لكل حجم نافذة، ثم أكبر حجم شبه ممتلئ (مركزه
      // أدق من نافذة صغيرة داخل العلامة)، وإلا أفضل امتلاء عموماً.
      (double, double, double)? chosen; // امتلاء، مركز x، مركز y
      (double, double, double)? bestOverall;
      for (var s = minS; s <= maxS; s += 2) {
        var bestFill = 0.0;
        var bestCx = 0.0, bestCy = 0.0;
        for (var y = y0; y + s <= min(y1, h); y += step) {
          for (var x = x0; x + s <= min(x1, w); x += step) {
            final fill = rectDark(x, y, s) / (s * s);
            if (fill > bestFill) {
              bestFill = fill;
              bestCx = x + s / 2;
              bestCy = y + s / 2;
            }
          }
        }
        if (bestOverall == null || bestFill > bestOverall.$1) {
          bestOverall = (bestFill, bestCx, bestCy);
        }
        if (bestFill >= 0.86) {
          chosen = (bestFill, bestCx, bestCy);
        }
      }
      final pick = chosen ?? bestOverall;
      if (pick == null || pick.$1 < 0.6) {
        ok = false;
        break;
      }
      centers.add((pick.$2, pick.$3));
    }
    if (ok && _quadSane(centers, w, h)) return centers;
  }
  return null;
}

/// تحقق هندسي: رباعي العلامات قريب من مستطيل الورقة (نسبة أبعاد
/// ربع A4 نحو 0.71) حتى لا تُقبل بقع سوداء عشوائية.
bool _quadSane(List<(double, double)> c, int w, int h) {
  double dist((double, double) a, (double, double) b) =>
      sqrt((a.$1 - b.$1) * (a.$1 - b.$1) + (a.$2 - b.$2) * (a.$2 - b.$2));
  final topW = dist(c[0], c[1]);
  final bottomW = dist(c[3], c[2]);
  final leftH = dist(c[0], c[3]);
  final rightH = dist(c[1], c[2]);
  if (topW < w * 0.35 || leftH < h * 0.35) return false;
  final widthRatio = topW / bottomW;
  final heightRatio = leftH / rightH;
  if (widthRatio < 0.72 || widthRatio > 1.38) return false;
  if (heightRatio < 0.72 || heightRatio > 1.38) return false;
  final aspect = ((topW + bottomW) / 2) / ((leftH + rightH) / 2);
  // المسافة بين مراكز العلامات: العرض 237.6 والارتفاع 360.9 نقطة.
  return aspect > 0.5 && aspect < 0.85;
}

/// احتياط: كشف المكوّنات المتصلة الأصلي (15) لمربعات مصمتة معزولة.
List<(double, double)>? _markersByBlobs(Uint8List gray, int w, int h) {
  final threshold = _otsu(gray);
  final imgArea = w * h;
  final candidates = _darkBlobs(gray, w, h, threshold).where((b) {
    final frac = b.area / imgArea;
    final aspect = b.bw / b.bh;
    return frac > 0.00035 &&
        frac < 0.02 &&
        b.fill > 0.68 &&
        aspect > 0.45 &&
        aspect < 2.2;
  }).toList();
  if (candidates.length < 4) return null;

  final corners = <(double, double)>[
    (0, 0),
    (w.toDouble(), 0),
    (w.toDouble(), h.toDouble()),
    (0, h.toDouble()),
  ];
  final picked = <_Blob>[];
  for (final (cx, cy) in corners) {
    _Blob? best;
    var bestDist = double.infinity;
    for (final b in candidates) {
      if (picked.contains(b)) continue;
      final inX = cx == 0 ? b.cx < w * 0.42 : b.cx > w * 0.58;
      final inY = cy == 0 ? b.cy < h * 0.42 : b.cy > h * 0.58;
      if (!inX || !inY) continue;
      final d = (b.cx - cx) * (b.cx - cx) + (b.cy - cy) * (b.cy - cy);
      if (d < bestDist) {
        bestDist = d;
        best = b;
      }
    }
    if (best == null) return null;
    picked.add(best);
  }
  final centers = picked.map((b) => (b.cx, b.cy)).toList();
  return _quadSane(centers, w, h) ? centers : null;
}

/// تحويل منظوري من 4 نقاط مصدر إلى 4 نقاط هدف (حل نظام خطي 8×8).
class Homography {
  final List<double> m; // 8 معاملات، التاسع = 1
  const Homography(this.m);

  (double, double) map(double x, double y) {
    final den = m[6] * x + m[7] * y + 1;
    return ((m[0] * x + m[1] * y + m[2]) / den,
        (m[3] * x + m[4] * y + m[5]) / den);
  }

  static Homography? fromPoints(
      List<(double, double)> src, List<(double, double)> dst) {
    // A * m = b
    final a = List.generate(8, (_) => List<double>.filled(9, 0));
    for (var i = 0; i < 4; i++) {
      final (x, y) = src[i];
      final (u, v) = dst[i];
      a[2 * i] = <double>[x, y, 1, 0, 0, 0, -u * x, -u * y, u];
      a[2 * i + 1] = <double>[0, 0, 0, x, y, 1, -v * x, -v * y, v];
    }
    for (var col = 0; col < 8; col++) {
      var pivot = col;
      for (var r = col + 1; r < 8; r++) {
        if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
      }
      if (a[pivot][col].abs() < 1e-12) return null;
      if (pivot != col) {
        final t = a[col];
        a[col] = a[pivot];
        a[pivot] = t;
      }
      final div = a[col][col];
      for (var c = col; c < 9; c++) {
        a[col][c] /= div;
      }
      for (var r = 0; r < 8; r++) {
        if (r == col) continue;
        final factor = a[r][col];
        if (factor == 0) continue;
        for (var c = col; c < 9; c++) {
          a[r][c] -= factor * a[col][c];
        }
      }
    }
    return Homography(<double>[for (var i = 0; i < 8; i++) a[i][8]]);
  }
}

double _meanInDisc(
    Uint8List gray, int w, int h, double cx, double cy, double r) {
  final x0 = max(0, (cx - r).floor());
  final x1 = min(w - 1, (cx + r).ceil());
  final y0 = max(0, (cy - r).floor());
  final y1 = min(h - 1, (cy + r).ceil());
  var sum = 0.0;
  var n = 0;
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      final dx = x - cx;
      final dy = y - cy;
      if (dx * dx + dy * dy <= r * r) {
        sum += gray[y * w + x];
        n++;
      }
    }
  }
  return n == 0 ? 255 : sum / n;
}

double _meanInRing(Uint8List gray, int w, int h, double cx, double cy,
    double rIn, double rOut) {
  final x0 = max(0, (cx - rOut).floor());
  final x1 = min(w - 1, (cx + rOut).ceil());
  final y0 = max(0, (cy - rOut).floor());
  final y1 = min(h - 1, (cy + rOut).ceil());
  var sum = 0.0;
  var n = 0;
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      final d2 = (x - cx) * (x - cx) + (y - cy) * (y - cy);
      if (d2 > rIn * rIn && d2 <= rOut * rOut) {
        sum += gray[y * w + x];
        n++;
      }
    }
  }
  return n == 0 ? 255 : sum / n;
}

/// قرار صف واحد من درجات امتلاء فقاعاته (قابل للاختبار منفصلاً).
OmrRow decideRow(List<double> scores) {
  if (scores.isEmpty) return const OmrRow(null, <double>[], true);
  final sorted = List<double>.of(scores)..sort((a, b) => b.compareTo(a));
  final best = sorted.first;
  final second = sorted.length > 1 ? sorted[1] : 0.0;
  final bestIdx = scores.indexOf(best);
  if (best < 22) {
    // كلها فاتحة: بلا إجابة، وواثقة إن لم يقترب شيء من الحد
    return OmrRow(null, scores, best >= 14);
  }
  if (best >= 38 && best - second >= 14) {
    return OmrRow(bestIdx, scores, false);
  }
  // تظليل خفيف أو فقاعتان: اقترح الأغمق وعلمها للمراجعة
  return OmrRow(bestIdx, scores, true);
}

/// يقرأ فقاعات ورقة كوز من صورة رمادية.
/// [bubbleCounts] عدد فقاعات كل صف بترتيب ورقة الطالب.
OmrResult readQuizBubbles(
  Uint8List gray,
  int w,
  int h,
  List<int> bubbleCounts,
) {
  final markers = findCornerMarkers(gray, w, h);
  if (markers == null) {
    return const OmrResult(false, <OmrRow>[],
        'لم تُرَ علامات الزوايا الأربع. صوّر ورقة الكوز الواحدة بعد قصّها '
        'بحيث تملأ الإطار، بإضاءة جيدة ودون ظل، والمربعات السوداء في '
        'زواياها ظاهرة كلها.');
  }
  final hom = Homography.fromPoints(quizMarkCenters(), markers);
  if (hom == null) {
    return const OmrResult(
        false, <OmrRow>[], 'تعذّرت محاذاة الصورة مع الورقة.');
  }
  final n = bubbleCounts.length;
  final rows = <OmrRow>[];
  for (var row = 0; row < n; row++) {
    final scores = <double>[];
    for (var opt = 0; opt < bubbleCounts[row]; opt++) {
      final (nx, ny) =
          quizBubbleCenter(n, row, opt, bubbleCount: bubbleCounts[row]);
      final (px, py) = hom.map(nx, ny);
      // نصف قطر الفقاعة بالبكسل من مقياس التحويل المحلي
      final (qx, qy) = hom.map(nx + quizBubbleRadius / quizSlipW, ny);
      final rPx = max(3.0, sqrt((qx - px) * (qx - px) + (qy - py) * (qy - py)));
      final inner = _meanInDisc(gray, w, h, px, py, rPx * 0.62);
      final bg = _meanInRing(gray, w, h, px, py, rPx * 1.35, rPx * 1.8);
      scores.add(bg - inner);
    }
    rows.add(decideRow(scores));
  }
  return OmrResult(true, rows);
}
