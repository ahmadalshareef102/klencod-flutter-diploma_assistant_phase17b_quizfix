import 'package:flutter/material.dart';

/// عرض مريح للشاشات العريضة: يتوسّط المحتوى بعرض أقصى ويملأ الباقي بلون الخلفية.
class DesktopFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const DesktopFrame({super.key, required this.child, this.maxWidth = 1000});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < maxWidth + 120) return child;
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      );
    });
  }
}

/// مسار صفحة يطبّق [DesktopFrame] تلقائياً.
class AppRoute<T> extends MaterialPageRoute<T> {
  AppRoute({required WidgetBuilder builder, super.settings})
      : super(builder: (ctx) => DesktopFrame(child: builder(ctx)));
}

/// قائمة تتحول إلى عمودين على الشاشة العريضة.
class AdaptiveListView extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final double twoColumnsFrom;

  const AdaptiveListView({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.padding = const EdgeInsets.all(16),
    this.spacing = 10,
    this.twoColumnsFrom = 760,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < twoColumnsFrom) {
        return ListView.separated(
          padding: padding,
          itemCount: itemCount,
          separatorBuilder: (_, __) => SizedBox(height: spacing),
          itemBuilder: itemBuilder,
        );
      }
      final resolved = padding.resolve(Directionality.of(context));
      final inner = box.maxWidth - resolved.left - resolved.right;
      final w = (inner - 12) / 2;
      // صفوف ببناء كسول: لا تُبنى إلا العناصر الظاهرة
      // (المرحلة 13، أداء الدفعات الكبيرة على الشاشات العريضة).
      final rows = (itemCount + 1) ~/ 2;
      return ListView.builder(
        padding: padding,
        itemCount: rows,
        itemBuilder: (context, row) {
          final first = row * 2;
          final second = first + 1;
          return Padding(
            padding: EdgeInsets.only(bottom: row == rows - 1 ? 0 : spacing),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(width: w, child: itemBuilder(context, first)),
                const SizedBox(width: 12),
                SizedBox(
                  width: w,
                  child: second < itemCount
                      ? itemBuilder(context, second)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          );
        },
      );
    });
  }
}
