import 'package:flutter/material.dart';

import '../data/handwriting_recognizer.dart';
import '../data/vocabulary.dart';
import '../theme.dart';

/// Nét viết tay: mỗi nét là một dãy điểm, toạ độ chuẩn hoá 0..1 theo khung để
/// vẽ lại được ở ô thu nhỏ trong danh sách.
typedef Strokes = List<List<Offset>>;

/// Dừng ở dòng xanh bao lâu trước khi tự đóng.
const autoPassDelay = Duration(milliseconds: 900);

/// Máy chấm dùng chung; test thay bằng bản có MockClient.
HandwritingRecognizer handwritingRecognizer = HandwritingRecognizer();

/// Kết quả một lần viết: các nét + đúng/sai (máy chấm, người sửa được).
class HandwritingResult {
  const HandwritingResult(this.strokes, this.correct);
  final Strokes strokes;
  final bool correct;
}

/// Mở khung viết cho [word]: viết → "Chấm" → máy đọc chữ viết tay, gợi ý
/// khớp bao nhiêu % (xanh/đỏ) kèm đáp án. Từ [autoPassPercent] trở lên thì tự
/// tính "Nhớ rồi" và đóng; dưới mức đó (hoặc mất mạng) người học tự bấm
/// Nhớ rồi / Chưa nhớ như cũ.
Future<HandwritingResult?> showHandwritingSheet(
  BuildContext context, {
  required Word word,
  Strokes initial = const [],
}) {
  return showModalBottomSheet<HandwritingResult>(
    context: context,
    isScrollControlled: true,
    // Kéo trên khung viết không được làm sập sheet.
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _HandwritingSheet(word: word, initial: initial),
  );
}

class _HandwritingSheet extends StatefulWidget {
  const _HandwritingSheet({required this.word, required this.initial});
  final Word word;
  final Strokes initial;

  @override
  State<_HandwritingSheet> createState() => _HandwritingSheetState();
}

class _HandwritingSheetState extends State<_HandwritingSheet> {
  late final Strokes _strokes = [
    for (final s in widget.initial) [...s],
  ];
  bool _revealed = false;
  bool _checking = false;

  /// % khớp máy gợi ý; null = chưa chấm hoặc không chấm được.
  int? _percent;

  /// Chữ máy đọc được (ứng viên khớp nhất).
  String? _read;
  String? _error;

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final cands = await handwritingRecognizer.recognize(_strokes);
      final r = scoreCandidates(widget.word, cands);
      _percent = r.percent;
      _read = r.read;
    } on RecognizeException catch (e) {
      _percent = null;
      _error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _revealed = true;
    });
    final pct = _percent;
    if (pct != null && pct >= autoPassPercent) {
      // Cho kịp thấy dòng xanh rồi mới về danh sách.
      await Future<void>.delayed(autoPassDelay);
      if (mounted) _done(true);
    }
  }

  void _done(bool correct) =>
      Navigator.pop(context, HandwritingResult(_copy, correct));

  Strokes get _copy => [
    for (final s in _strokes) [...s],
  ];

  Widget _verdictLine(Palette c) {
    final pct = _percent;
    final pass = pct != null && pct >= autoPassPercent;
    final color = pct == null ? c.inkSoft : (pass ? c.matcha : c.shu);
    final read = _read;
    return Row(
      children: [
        Icon(
          pct == null
              ? Icons.info_outline_rounded
              : (pass ? Icons.check_circle_rounded : Icons.cancel_rounded),
          color: color,
          size: 22,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (pct == null)
                  TextSpan(
                    text: '${_error ?? 'Không chấm được.'} Tự so với đáp án.',
                  )
                else ...[
                  TextSpan(
                    text: 'Khớp $pct%',
                    style: TextStyle(fontWeight: FontWeight.w700, color: color),
                  ),
                  TextSpan(
                    text: read == null || read.isEmpty
                        ? ' · máy không đọc ra chữ'
                        : ' · máy đọc: $read',
                  ),
                  if (pass) const TextSpan(text: ' · tính là nhớ rồi'),
                ],
              ],
            ),
            style: TextStyle(fontSize: 15, color: c.inkSoft, height: 1.35),
          ),
        ),
      ],
    );
  }

  List<Widget> _actions(Palette c) {
    final pct = _percent;
    if (pct != null && pct >= autoPassPercent) return const [];
    return [
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _done(false),
              style: OutlinedButton.styleFrom(foregroundColor: c.shu),
              child: const Text('Chưa nhớ'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: () => _done(true),
              style: FilledButton.styleFrom(backgroundColor: c.matcha),
              child: const Text('Nhớ rồi'),
            ),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final w = widget.word;
    final kanji = w.kanji?.trim();
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        16 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.sheet),
        ),
      ),
      child: SingleChildScrollView(
        // Cuộn chỉ khi màn quá thấp; kéo trong khung viết vẫn là vẽ.
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    w.meaning,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 1.6,
              child: DrawingPad(
                strokes: _strokes,
                onChanged: () => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _strokes.isEmpty
                      ? null
                      : () => setState(_strokes.removeLast),
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Hoàn tác'),
                ),
                TextButton.icon(
                  onPressed: _strokes.isEmpty
                      ? null
                      : () => setState(_strokes.clear),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Xoá hết'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!_revealed)
              FilledButton(
                onPressed: _strokes.isEmpty || _checking ? null : _check,
                child: Text(_checking ? 'Đang chấm…' : 'Chấm'),
              )
            else ...[
              _verdictLine(c),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: c.aiWash,
                  borderRadius: BorderRadius.circular(Radii.control),
                ),
                child: Column(
                  children: [
                    Text(
                      w.reading.isEmpty ? w.word : w.reading,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (kanji != null && kanji.isNotEmpty && kanji != w.reading)
                      Text(
                        kanji,
                        style: TextStyle(fontSize: 18, color: c.inkSoft),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ..._actions(c),
            ],
          ],
        ),
      ),
    );
  }
}

/// Khung vẽ bằng ngón tay / chuột / bút. Sửa thẳng [strokes] rồi gọi [onChanged].
class DrawingPad extends StatelessWidget {
  const DrawingPad({super.key, required this.strokes, required this.onChanged});

  final Strokes strokes;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        Offset norm(Offset p) => Offset(
          (p.dx / size.width).clamp(0.0, 1.0),
          (p.dy / size.height).clamp(0.0, 1.0),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(Radii.control),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.paper,
              border: Border.all(color: c.edge),
              borderRadius: BorderRadius.circular(Radii.control),
            ),
            // Listener chứ không GestureDetector: chạm là có nét ngay, không
            // đợi bộ nhận cử chỉ phân xử kéo hay chạm.
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                strokes.add([norm(e.localPosition)]);
                onChanged();
              },
              onPointerMove: (e) {
                if (strokes.isEmpty) return;
                strokes.last.add(norm(e.localPosition));
                onChanged();
              },
              child: CustomPaint(
                size: size,
                painter: StrokesPainter(
                  strokes,
                  ink: c.ink,
                  guide: c.line,
                  width: 5,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Vẽ nét (toạ độ chuẩn hoá) lên khung bất kỳ cỡ nào. [guide] khác null thì
/// kẻ thêm đường giữa mờ như vở tập viết.
class StrokesPainter extends CustomPainter {
  StrokesPainter(this.strokes, {required this.ink, this.guide, this.width = 5})
    : _version = strokes.fold(0, (n, s) => n + s.length);

  final Strokes strokes;
  final Color ink;
  final Color? guide;
  final double width;
  final int _version;

  @override
  void paint(Canvas canvas, Size size) {
    final g = guide;
    if (g != null) {
      final dash = Paint()
        ..color = g
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(
          Offset(x, size.height / 2),
          Offset(x + 5, size.height / 2),
          dash,
        );
      }
    }
    final p = Paint()
      ..color = ink
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.isEmpty) continue;
      final pts = [
        for (final o in s) Offset(o.dx * size.width, o.dy * size.height),
      ];
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, width / 2, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(StrokesPainter old) =>
      old._version != _version ||
      old.strokes.length != strokes.length ||
      old.ink != ink;
}
