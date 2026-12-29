import 'dart:math';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/correct_client.dart';
import '../data/grammar.dart';
import '../data/sentence_hints.dart';
import '../quiz/grammar_quiz.dart';
import '../theme.dart';
import 'correction_view.dart';
import 'lesson_picker.dart';

/// Mục Luyện dịch: một tờ bài gồm vài câu tiếng Việt (kèm gợi ý từ), anh dịch
/// hết sang tiếng Nhật rồi nộp cho AI chữa — như chép đề vào sổ rồi nhờ cô
/// giáo chữa: từng câu, bảng Anh viết | Sửa | Vì sao, ngữ pháp bài mấy, tổng
/// kết và ba câu mới đánh vào lỗi vừa mắc.
class TranslationScreen extends StatefulWidget {
  const TranslationScreen({super.key, this.client});

  /// Ghi đè cho test.
  final CorrectClient? client;

  @override
  State<TranslationScreen> createState() => _TranslationScreenState();
}

class _TranslationScreenState extends State<TranslationScreen> {
  Set<int> _lessons = const {};
  List<WorkItem>? _items;
  List<TextEditingController> _inputs = const [];
  Correction? _correction;
  Map<String, dynamic>? _rawCorrection;
  bool _loading = false;
  String? _error;
  bool _restored = false;

  late final CorrectClient _client = widget.client ?? CorrectClient();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final saved = AppScope.of(context).settings.translateWork;
    if (saved == null) return;
    final items = [
      for (final it in (saved['items'] as List? ?? const []))
        if (it is Map) WorkItem.fromJson(it.cast()),
    ];
    if (items.isEmpty) return;
    _lessons = {
      for (final n in (saved['lessons'] as List? ?? const []))
        if (n is num) n.toInt(),
    };
    _setItems(items);
    final raw = saved['correction'];
    if (raw is Map) {
      _rawCorrection = raw.cast();
      _correction = Correction.fromJson(_rawCorrection!);
    }
  }

  @override
  void dispose() {
    for (final c in _inputs) {
      c.dispose();
    }
    super.dispose();
  }

  void _setItems(List<WorkItem> items) {
    for (final c in _inputs) {
      c.dispose();
    }
    _items = items;
    _inputs = [
      for (final it in items)
        TextEditingController(text: it.user)..addListener(_save),
    ];
  }

  List<WorkItem> get _currentWork => [
    for (var i = 0; i < _items!.length; i++)
      _items![i].withUser(_inputs[i].text.trim()),
  ];

  /// Cất bài vào cài đặt (cài đặt tự trì hoãn ghi, gõ liên tục không sao).
  void _save() {
    if (_items == null) return;
    AppScope.of(context).settings.translateWork = {
      'lessons': (_lessons.toList()..sort()),
      'items': [for (final it in _currentWork) it.toJson()],
      if (_rawCorrection != null) 'correction': _rawCorrection,
    };
  }

  Future<void> _pick() async {
    final picked = await showLessonPicker(context, initial: _lessons);
    if (picked is PickLessons && mounted) {
      setState(() => _lessons = picked.lessons);
    }
  }

  /// Câu dùng được: đã lọc rác, không quá dài (gõ trên điện thoại vốn chậm).
  List<Sentence> _pool() => [
    for (final s in AppScope.of(context).grammar.sentences)
      if ((_lessons.isEmpty || _lessons.contains(s.lesson)) &&
          GrammarQuizBuilder.usable(s) &&
          s.jaKana.length <= 24)
        s,
  ];

  void _start() {
    final scope = AppScope.of(context);
    final pool = _pool()..shuffle(Random());
    if (pool.isEmpty) return;
    final maxLesson = _lessons.isEmpty ? 50 : _lessons.reduce(max);
    final withHints = scope.settings.translateHints;
    final items = [
      for (final s in pool.take(scope.settings.translateCount))
        WorkItem(
          vi: s.vi,
          ref: s.jaKanji,
          hints: withHints
              ? sentenceHints(s, scope.vocabulary, maxLesson: maxLesson)
              : const [],
        ),
    ];
    setState(() {
      _setItems(items);
      _correction = null;
      _rawCorrection = null;
      _error = null;
    });
    _save();
  }

  void _doNext() {
    final next = _correction?.next ?? const [];
    if (next.isEmpty) return;
    setState(() {
      _setItems(next);
      _correction = null;
      _rawCorrection = null;
      _error = null;
    });
    _save();
  }

  void _quit() {
    for (final c in _inputs) {
      c.dispose();
    }
    setState(() {
      _items = null;
      _inputs = const [];
      _correction = null;
      _rawCorrection = null;
      _error = null;
    });
    AppScope.of(context).settings.translateWork = null;
  }

  Future<void> _submit() async {
    final work = _currentWork;
    if (work.every((w) => w.user.isEmpty)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _client.correct(work, lessons: _lessons);
      if (!mounted) return;
      setState(() {
        _items = work;
        _correction = r.correction;
        _rawCorrection = r.raw;
      });
      _save();
    } on CorrectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Sửa lại bài vừa chữa rồi nộp lần nữa.
  void _edit() {
    setState(() {
      _correction = null;
      _rawCorrection = null;
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) return _intro(context);
    final corr = _correction;
    if (corr != null) return _result(context, items, corr);
    return _worksheet(context, items);
  }

  String get _lessonLabel {
    if (_lessons.isEmpty) return 'Tất cả bài';
    final ls = _lessons.toList()..sort();
    if (ls.length <= 3) return ls.map((n) => 'Bài $n').join(', ');
    return 'Bài ${ls.first}–${ls.last} (${ls.length} bài)';
  }

  Widget _intro(BuildContext context) {
    final c = context.c;
    final s = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final pool = _pool().length;
        final n = min(s.translateCount, pool);
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
          children: [
            Text(
              'Luyện dịch Việt → Nhật',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Dịch cả tờ bài rồi nộp, AI chữa từng câu: chỗ sai, vì sao, '
              'ngữ pháp bài mấy, rồi ra 3 câu mới đánh vào lỗi vừa mắc.',
              style: TextStyle(fontSize: 14, height: 1.45, color: c.inkSoft),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: Text('$_lessonLabel ▼'),
            ),
            const SizedBox(height: 14),
            Text('SỐ CÂU', style: _cap(c)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final k in const [5, 8, 10, 12])
                  ChoiceChip(
                    label: Text('$k câu'),
                    selected: s.translateCount == k,
                    onSelected: (_) => s.translateCount = k,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.translateHints,
              onChanged: (v) => s.translateHints = v,
              title: const Text('Gợi ý từ trong ngoặc'),
              subtitle: const Text('Ví dụ: Cái ô kia là của ai? (かさ)'),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: n == 0 ? null : _start,
              child: Text(n == 0 ? 'Không có câu nào' : 'Bắt đầu · $n câu'),
            ),
          ],
        );
      },
    );
  }

  Widget _worksheet(BuildContext context, List<WorkItem> items) {
    final c = context.c;
    final filled = _inputs.where((t) => t.text.trim().isNotEmpty).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${items.length} câu · đã dịch $filled',
                  style: TextStyle(fontSize: 13.5, color: c.inkSoft),
                ),
              ),
              TextButton(
                onPressed: _loading ? null : _quit,
                child: const Text('Bỏ bài'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            itemCount: items.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${i + 1}. ${items[i].prompt}',
                    style: TextStyle(fontSize: 15.5, height: 1.4, color: c.ink),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _inputs[i],
                    enabled: !_loading,
                    minLines: 1,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    textInputAction: i == items.length - 1
                        ? TextInputAction.done
                        : TextInputAction.next,
                    style: TextStyle(fontSize: 17, color: c.ink),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Gõ câu tiếng Nhật',
                      hintStyle: TextStyle(fontSize: 14, color: c.inkFaint),
                      filled: true,
                      fillColor: c.paper,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Radii.control),
                        borderSide: BorderSide(color: c.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Radii.control),
                        borderSide: BorderSide(color: c.ai, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: c.shu),
                  ),
                ),
              FilledButton.icon(
                onPressed: _loading || filled == 0 ? null : _submit,
                icon: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(
                  _loading ? 'AI đang chữa… (10–40 giây)' : 'Nộp cho AI chữa',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _result(BuildContext context, List<WorkItem> items, Correction corr) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        CorrectionScore(correction: corr),
        const SizedBox(height: 12),
        for (var i = 0; i < corr.items.length && i < items.length; i++)
          CorrectionCard(index: i, work: items[i], item: corr.items[i]),
        CorrectionSummary(
          correction: corr,
          onDoNext: corr.next.isEmpty ? null : _doNext,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _edit,
                child: const Text('Sửa bài, nộp lại'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: _quit,
                child: const Text('Bài mới'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  TextStyle _cap(Palette c) => TextStyle(
    fontSize: 12,
    letterSpacing: 1.2,
    fontWeight: FontWeight.w600,
    color: c.inkFaint,
  );
}
