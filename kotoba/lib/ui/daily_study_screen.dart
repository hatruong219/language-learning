import 'dart:math';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/daily_plan.dart';
import '../data/review_schedule.dart';
import '../data/vocabulary.dart';
import '../theme.dart';
import 'handwriting_pad.dart';

/// Tab "Học ngay": đúng nội dung của HÔM NAY trong lịch tuần.
///
/// Hai cột: nghĩa tiếng Việt (luôn hiện) | ô trả lời. Chế độ Gõ thì ô là ô nhập;
/// chế độ Viết thì chạm vào ô mở khung viết tay — viết giúp nhớ mặt chữ lâu hơn.
class DailyStudyScreen extends StatefulWidget {
  const DailyStudyScreen({super.key, this.now});

  /// Ghi đè giờ cho test.
  final DateTime Function()? now;

  @override
  State<DailyStudyScreen> createState() => _DailyStudyScreenState();
}

class _DailyStudyScreenState extends State<DailyStudyScreen> {
  /// Nét viết trong phiên (không lưu): mở lại ô thì thấy nét cũ.
  final Map<String, Strokes> _strokes = {};

  /// Ô gõ, tạo khi cần.
  final Map<String, TextEditingController> _inputs = {};

  /// Hạt giống xáo trộn: đổi mỗi lần mở app hoặc bấm "Xáo lại", giữ nguyên
  /// trong lúc học để danh sách không nhảy mỗi lần chấm một ô.
  int _seed = Random().nextInt(1 << 31);

  /// Chụp danh sách từ gắn sao lúc mở ngày — bấm thêm một từ vào "chưa nhớ"
  /// thì nó không được nhảy vào giữa danh sách đang học.
  String? _snapDay;
  DayPlan? _snapPlan;
  List<String> _snapStarred = const [];

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void dispose() {
    for (final c in _inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _resnapIfNeeded(String day, DayPlan plan) {
    if (_snapDay == day && _snapPlan == plan) return;
    final scope = AppScope.of(context);
    _snapDay = day;
    _snapPlan = plan;
    _snapStarred = scope.progress.starredIds.toList();
  }

  void _mark(String day, Word w, bool correct) {
    final scope = AppScope.of(context);
    scope.settings.setDailyResult(day, w.id, correct);
    scope.progress.record(w.id, correct: correct);
  }

  Future<void> _write(String day, Word w) async {
    final res = await showHandwritingSheet(
      context,
      word: w,
      initial: _strokes[w.id] ?? const [],
    );
    if (res == null || !mounted) return;
    setState(() => _strokes[w.id] = res.strokes);
    _mark(day, w, res.correct);
  }

  void _type(String day, Word w, String input) {
    if (input.trim().isEmpty) return;
    final scope = AppScope.of(context);
    final ok = w.check(input, leniency: scope.leniency).correct;
    _mark(day, w, ok);
  }

  void _reset(String day) {
    AppScope.of(context).settings.clearDailyResults(day);
    setState(() {
      _strokes.clear();
      for (final c in _inputs.values) {
        c.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final now = _now();
        final day = dayKey(now);
        final plan = s.dailyPlanOn(day);
        _resnapIfNeeded(day, plan);
        final sections = sectionsFor(plan, scope.vocabulary, _snapStarred);
        final results = s.dailyResultsOn(day);
        final total = sections.fold(0, (n, x) => n + x.words.length);
        final ok = results.values.where((v) => v).length;
        final ng = results.values.where((v) => !v).length;
        return _body(context, day, now, plan, sections, results, total, ok, ng);
      },
    );
  }

  Widget _body(
    BuildContext context,
    String day,
    DateTime now,
    DayPlan plan,
    List<StudySection> sections,
    Map<String, bool> results,
    int total,
    int ok,
    int ng,
  ) {
    final c = context.c;
    final s = AppScope.of(context).settings;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${dayLabel(now)} · ${plan.label}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$total từ · Đúng $ok · Sai $ng',
            style: TextStyle(fontSize: 13, color: c.inkSoft),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.draw_outlined, size: 18),
                      label: Text('Viết'),
                    ),
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.keyboard_outlined, size: 18),
                      label: Text('Gõ'),
                    ),
                  ],
                  selected: {s.dailyWrite},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => s.dailyWrite = v.first,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: s.dailyShuffle ? 'Xáo lại' : 'Xáo trộn thứ tự',
                isSelected: s.dailyShuffle,
                onPressed: () {
                  setState(() => _seed = Random().nextInt(1 << 31));
                  s.dailyShuffle = true;
                },
                style: IconButton.styleFrom(
                  backgroundColor: s.dailyShuffle ? c.aiWash : null,
                  foregroundColor: s.dailyShuffle ? c.ai : null,
                ),
                icon: const Icon(Icons.shuffle_rounded),
              ),
              if (s.dailyShuffle)
                IconButton(
                  tooltip: 'Theo thứ tự bài',
                  onPressed: () => s.dailyShuffle = false,
                  icon: const Icon(Icons.format_list_numbered_rounded),
                ),
              IconButton(
                tooltip: 'Làm lại từ đầu',
                onPressed: results.isEmpty ? null : () => _reset(day),
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ],
          ),
        ],
      ),
    );

    if (sections.isEmpty) {
      return ListView(
        children: [
          header,
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              plan.isEmpty
                  ? 'Hôm nay chưa có nội dung. Sang tab "Lịch tuần" để chọn bài.'
                  : 'Không có từ nào để học trong nội dung hôm nay.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: c.inkSoft, height: 1.4),
            ),
          ),
        ],
      );
    }

    // Phẳng hoá: tiêu đề nhóm + từng dòng, để ListView dựng lười. Xáo trộn
    // thì trộn lẫn mọi nhóm, bỏ tiêu đề — còn tiêu đề "Bài 1" là còn gợi ý.
    final items = <Object>[];
    if (s.dailyShuffle) {
      items.addAll(
        [for (final sec in sections) ...sec.words]..shuffle(Random(_seed)),
      );
    } else {
      for (final sec in sections) {
        items.add(sec.title);
        items.addAll(sec.words);
      }
    }
    final write = s.dailyWrite;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return header;
        final it = items[i - 1];
        if (it is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(
              it.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
                color: c.inkFaint,
              ),
            ),
          );
        }
        final w = it as Word;
        return _DailyRow(
          key: ValueKey(w.id),
          word: w,
          write: write,
          result: results[w.id],
          strokes: _strokes[w.id],
          controller: write
              ? null
              : _inputs.putIfAbsent(w.id, TextEditingController.new),
          onWrite: () => _write(day, w),
          onSubmit: (v) => _type(day, w, v),
          onClear: () {
            s.setDailyResult(day, w.id, null);
            _inputs[w.id]?.clear();
            setState(() => _strokes.remove(w.id));
          },
        );
      },
    );
  }
}

class _DailyRow extends StatelessWidget {
  const _DailyRow({
    super.key,
    required this.word,
    required this.write,
    required this.result,
    required this.strokes,
    required this.controller,
    required this.onWrite,
    required this.onSubmit,
    required this.onClear,
  });

  final Word word;
  final bool write;
  final bool? result;
  final Strokes? strokes;
  final TextEditingController? controller;
  final VoidCallback onWrite;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final mark = result;
    final edge = mark == null ? c.edge : (mark ? c.matcha : c.shu);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: c
          .cardBox(radius: Radii.row)
          .copyWith(
            border: Border.all(color: edge, width: mark == null ? 1 : 1.5),
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  word.meaning,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: c.ink,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: write ? _writeCell(c) : _typeCell(c)),
            ],
          ),
          if (mark != null) _answerLine(context, c, mark),
        ],
      ),
    );
  }

  Widget _writeCell(Palette c) {
    final s = strokes;
    return InkWell(
      onTap: onWrite,
      borderRadius: BorderRadius.circular(Radii.control),
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          color: c.paper,
          borderRadius: BorderRadius.circular(Radii.control),
          border: Border.all(color: c.line),
        ),
        child: s == null || s.isEmpty
            ? Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.draw_outlined, size: 18, color: c.inkFaint),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Chạm để viết',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.inkFaint),
                      ),
                    ),
                  ],
                ),
              )
            : CustomPaint(
                painter: StrokesPainter(s, ink: c.ink, width: 2),
                size: Size.infinite,
              ),
      ),
    );
  }

  Widget _typeCell(Palette c) {
    return TextField(
      controller: controller,
      textAlign: TextAlign.center,
      textInputAction: TextInputAction.done,
      onSubmitted: onSubmit,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Gõ chữ Nhật',
        hintStyle: TextStyle(fontSize: 13, color: c.inkFaint),
        filled: true,
        fillColor: c.paper,
        contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide(color: c.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide(color: c.ai, width: 1.5),
        ),
        suffixIcon: IconButton(
          tooltip: 'Kiểm tra',
          visualDensity: VisualDensity.compact,
          onPressed: () => onSubmit(controller?.text ?? ''),
          icon: Icon(Icons.check_rounded, color: c.ai, size: 20),
        ),
      ),
    );
  }

  Widget _answerLine(BuildContext context, Palette c, bool ok) {
    final progress = AppScope.of(context).progress;
    final kanji = word.kanji?.trim();
    final shown = [
      word.reading.isEmpty ? word.word : word.reading,
      if (kanji != null && kanji.isNotEmpty && kanji != word.reading) kanji,
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
                size: 18,
                color: ok ? c.matcha : c.shu,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  shown,
                  style: TextStyle(fontSize: 17, color: c.ink),
                ),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: progress.starListenable(word.id),
                builder: (context, starred, _) => TextButton.icon(
                  onPressed: () => progress.setStarred(word.id, !starred),
                  style: TextButton.styleFrom(
                    foregroundColor: starred ? c.kincha : c.inkSoft,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: Icon(
                    starred ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    starred ? 'Đã vào chưa nhớ' : 'Thêm vào chưa nhớ',
                  ),
                ),
              ),
              TextButton(
                onPressed: onClear,
                style: TextButton.styleFrom(
                  foregroundColor: c.inkFaint,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Làm lại'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
