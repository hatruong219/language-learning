import 'package:flutter/material.dart';

import '../data/correct_client.dart';
import '../theme.dart';

/// Chuỗi có `**...**` → TextSpan, phần trong dấu sao dùng [bold].
TextSpan markedSpan(String text, TextStyle base, TextStyle bold) {
  final parts = text.split('**');
  return TextSpan(
    style: base,
    children: [
      for (var i = 0; i < parts.length; i++)
        if (parts[i].isNotEmpty)
          TextSpan(text: parts[i], style: i.isOdd ? bold : null),
    ],
  );
}

/// Đầu bài chữa: điểm + nút làm tiếp.
class CorrectionScore extends StatelessWidget {
  const CorrectionScore({super.key, required this.correction});
  final Correction correction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = correction.items.length;
    final ok = correction.correctCount;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: c.cardBox(),
      child: Row(
        children: [
          Text(
            '$ok/$total',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: ok == total ? c.matcha : c.ai,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              ok == total
                  ? 'Đúng hết, giỏi lắm!'
                  : 'câu đúng. Xem chữa từng câu bên dưới.',
              style: TextStyle(fontSize: 14.5, color: c.inkSoft, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lời chữa một câu: Anh gõ / Đáp án, bảng lỗi, ngữ pháp.
class CorrectionCard extends StatelessWidget {
  const CorrectionCard({
    super.key,
    required this.index,
    required this.work,
    required this.item,
  });

  final int index;
  final WorkItem work;
  final CorrectionItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (icon, color, label) = switch (item.verdict) {
      Verdict.correct => (Icons.check_circle_rounded, c.matcha, 'Đúng hết'),
      Verdict.wrong => (Icons.cancel_rounded, c.shu, 'Có lỗi'),
      Verdict.blank => (
        Icons.remove_circle_outline_rounded,
        c.inkFaint,
        'Bỏ trống',
      ),
    };
    final base = TextStyle(fontSize: 15.5, height: 1.45, color: c.ink);
    final g = item.grammar;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: c
          .cardBox(radius: Radii.row)
          .copyWith(
            border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Câu ${index + 1}. ${work.vi}',
                  style: base.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 10),
          _Line(
            label: 'Bài làm',
            child: Text.rich(
              markedSpan(
                item.user.isEmpty
                    ? (work.user.isEmpty ? '(bỏ trống)' : work.user)
                    : item.user,
                base,
                base.copyWith(
                  color: c.shu,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: c.shu,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          _Line(
            label: 'Đáp án',
            child: Text.rich(
              markedSpan(
                item.answer,
                base,
                base.copyWith(color: c.matcha, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (item.errors.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ErrorTable(errors: item.errors),
          ],
          if (g.pattern.isNotEmpty || g.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            _GrammarBlock(grammar: g),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: c.inkFaint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _ErrorTable extends StatelessWidget {
  const _ErrorTable({required this.errors});
  final List<CorrectionError> errors;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final head = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: c.inkSoft,
    );
    final cell = TextStyle(fontSize: 14, height: 1.4, color: c.ink);
    Widget pad(Widget w) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      child: w,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.control),
      child: Table(
        border: TableBorder(horizontalInside: BorderSide(color: c.line)),
        columnWidths: const {
          0: FlexColumnWidth(1),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1.8),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: [
          TableRow(
            decoration: BoxDecoration(color: c.sunken),
            children: [
              pad(Text('Đã viết', style: head)),
              pad(Text('Sửa', style: head)),
              pad(Text('Vì sao', style: head)),
            ],
          ),
          for (final e in errors)
            TableRow(
              children: [
                pad(Text(e.wrote, style: cell.copyWith(color: c.shu))),
                pad(
                  Text(
                    e.fix,
                    style: cell.copyWith(
                      color: c.matcha,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                pad(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (e.kind.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: e.kind.contains('ngữ pháp')
                                ? c.aiWash
                                : c.kinchaWash,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            e.kind,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: e.kind.contains('ngữ pháp')
                                  ? c.ai
                                  : c.kincha,
                            ),
                          ),
                        ),
                      Text.rich(
                        markedSpan(
                          e.why,
                          cell,
                          cell.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _GrammarBlock extends StatelessWidget {
  const _GrammarBlock({required this.grammar});
  final CorrectionGrammar grammar;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final base = TextStyle(fontSize: 14.5, height: 1.45, color: c.ink);
    final bold = base.copyWith(fontWeight: FontWeight.w700, color: c.ai);
    final g = grammar;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.aiWash,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              style: base,
              children: [
                TextSpan(
                  text: g.lesson == null
                      ? 'Ngữ pháp: '
                      : 'Ngữ pháp (bài ${g.lesson}): ',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: c.inkSoft,
                  ),
                ),
                if (g.pattern.isNotEmpty)
                  TextSpan(text: g.pattern, style: bold),
                if (g.meaning.isNotEmpty)
                  markedSpan(' = ${g.meaning}', base, bold),
              ],
            ),
          ),
          for (final n in g.notes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: base.copyWith(color: c.inkFaint)),
                  Expanded(child: Text.rich(markedSpan(n, base, bold))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Cuối bài: tổng kết 2–3 dòng + 3 câu mới.
class CorrectionSummary extends StatelessWidget {
  const CorrectionSummary({
    super.key,
    required this.correction,
    required this.onDoNext,
  });

  final Correction correction;
  final VoidCallback? onDoNext;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final base = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    final bold = base.copyWith(fontWeight: FontWeight.w700);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: c.cardBox(radius: Radii.row),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('TỔNG KẾT', style: _cap(c)),
          const SizedBox(height: 6),
          for (final s in correction.summary)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(markedSpan(s, base, bold)),
            ),
          if (correction.next.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('3 CÂU MỚI ĐÁNH VÀO LỖI', style: _cap(c)),
            const SizedBox(height: 6),
            for (var i = 0; i < correction.next.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${i + 1}. ${correction.next[i].prompt}',
                  style: base,
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: onDoNext,
              child: const Text('Làm 3 câu này'),
            ),
          ],
        ],
      ),
    );
  }

  TextStyle _cap(Palette c) => TextStyle(
    fontSize: 12,
    letterSpacing: 1.2,
    fontWeight: FontWeight.w600,
    color: c.inkFaint,
  );
}
