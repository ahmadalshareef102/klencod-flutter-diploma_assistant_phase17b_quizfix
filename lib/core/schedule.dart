/// الجدولة التلقائية للدورات: ساعات يومية ثابتة، والجمعة عطلة أسبوعية.

/// عدد المحاضرات (أيام الدوام) = الساعات ÷ الساعات اليومية، مقرَّباً للأعلى.
int lecturesFor(int hours, double hoursPerDay) {
  if (hours <= 0 || hoursPerDay <= 0) return 0;
  return (hours / hoursPerDay - 1e-9).ceil();
}

bool isHoliday(DateTime d) => d.weekday == DateTime.friday;

/// تاريخ آخر محاضرة: يُحسب أول يوم دوام ابتداءً من [start] (إن صادف جمعة يُنقل للسبت)
/// ثم يُعدّ [lectures] يوم دوام متتالياً متخطياً أيام الجمعة.
DateTime endForLectures(DateTime start, int lectures) {
  var d = DateTime(start.year, start.month, start.day);
  var count = 0;
  while (true) {
    if (!isHoliday(d)) {
      count++;
      if (count >= lectures) return d;
    }
    d = d.add(const Duration(days: 1));
  }
}
