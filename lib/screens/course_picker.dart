import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// بطاقة اختيار الدورة (تفتح قائمة سفلية).
class CoursePicker extends StatelessWidget {
  final List<Course> courses;
  final int? selectedId;
  final ValueChanged<Course> onChanged;

  const CoursePicker({
    super.key,
    required this.courses,
    required this.selectedId,
    required this.onChanged,
  });

  Course? get _selected {
    for (final c in courses) {
      if (c.id == selectedId) return c;
    }
    return null;
  }

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<Course>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: <Widget>[
            const SectionTitle('اختر الدورة'),
            for (final c in courses)
              ListTile(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                selected: c.id == selectedId,
                leading: CircleAvatar(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: Text('${c.idx}',
                      style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700)),
                ),
                title: Text(c.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: c.id == selectedId
                    ? const Icon(Icons.check_circle, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = _selected;
    return AppCard(
      onTap: courses.isEmpty ? null : () => _open(context),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppColors.gradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              c == null ? '–' : '${c.idx}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('الدورة',
                    style:
                        TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                Text(
                  c?.name ?? 'لا توجد دورات',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const Icon(Icons.unfold_more_rounded),
        ],
      ),
    );
  }
}
