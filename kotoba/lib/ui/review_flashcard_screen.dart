import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../data/daily_flashcard.dart';
import '../data/srs.dart';
import '../data/vocabulary.dart';
import '../data/word_progress.dart';
import '../theme.dart';
import 'motion.dart';

/// Flashcard hôm nay: buổi lặp lại ngắt quãng (xem `data/srs.dart`).
///
/// Thẻ ôn/học lại: chạm để lật (xoay 3D), lật xong mới chấm được — bấm nút
/// hoặc vuốt: phải là "Đã nhớ", trái là "Chưa nhớ". Mặt trước là chữ Nhật (nhớ
/// nghĩa) ở mức thấp, từ mức 3 ngẫu nhiên hai chiều.
///
/// Từ mới: thẻ hiện sẵn cả chữ lẫn nghĩa để đọc, bấm "Tiếp"; xem hết cụm 5 từ
/// thì kiểm tra xáo trộn.
///
/// Mỗi lượt chấm lưu ngay, nên đóng (X) giữa chừng thì lần sau học tiếp đúng
/// chỗ; qua ngày thì buổi cũ bỏ, xếp buổi mới. Đóng khi chưa xong trả `false`.
class ReviewFlashcardScreen extends StatefulWidget {
  const ReviewFlashcardScreen({super.key, this.now});

  /// Giờ hiện tại, chỉ để test ghim ngày. Null thì lấy giờ máy.
  final DateTime Function()? now;

  @override
  State<ReviewFlashcardScreen> createState() => _ReviewFlashcardScreenState();
}

class _ReviewFlashcardScreenState extends State<ReviewFlashcardScreen>
    with TickerProviderStateMixin {
  DailyFlashcard? _fc;
  SrsSession? _s;

  /// Từ bấm "Chưa nhớ" trong lần mở này (để liệt kê ở màn xong).
  final _notYet = <Word>[];

  /// Từ đã gỡ khỏi "Cần học lại" trong lần mở này.
  int _cleared = 0;

  /// 0 = mặt trước, 1 = mặt sau.
  late final AnimationController _flip =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 380),
      )..addListener(() {
        // Nút bên dưới đổi theo mặt đang hiện: dựng lại đúng lúc thẻ quay qua
        // mốc giữa, không đợi hết hiệu ứng.
        final back = _flip.value > 0.5;
        if (back != _shownBack && mounted) setState(() => _shownBack = back);
      });
  bool _shownBack = false;

  /// Kéo ngang thẻ (px). Thả tay chưa đủ xa thì lò xo về 0.
  late final AnimationController _drag = AnimationController.unbounded(
    vsync: this,
  );

  static const _swipeDistance = 110.0;

  /// Style đặt riêng cho nút THAY style của theme, nên phải ghi lại font đóng
  /// gói — thiếu là chữ thành ô vuông hoặc đi tải font từ mạng.
  static const _buttonText = TextStyle(
    fontFamily: bundledFontFamily,
    fontFamilyFallback: bundledFontFallback,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );

  DateTime _now() => (widget.now ?? DateTime.now)();
  bool get _flipped => _flip.value > 0.5;

  @override
  void initState() {
    super.initState();
    // Xếp buổi (và gieo mức lần đầu) GHI vào kho, nên làm sau khung hình đầu:
    // ghi trong lúc đang dựng thì các nút đang nghe kho báo lỗi.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = AppScope.of(context);
      final fc = DailyFlashcard(
        settings: scope.settings,
        progress: scope.progress,
        vocabulary: scope.vocabulary,
      );
      setState(() {
        _fc = fc;
        _s = fc.today(_now());
        _skipMissing();
      });
    });
  }

  @override
  void dispose() {
    _flip.dispose();
    _drag.dispose();
    super.dispose();
  }

  Vocabulary get _vocab => AppScope.of(context).vocabulary;

  /// Bỏ qua thẻ của từ không còn trong bộ từ (dữ liệu đổi).
  void _skipMissing() {
    final s = _s!;
    while (!s.done && _vocab.byId(s.current!.id) == null) {
      s.pos++;
    }
  }

  SrsCard? get _card => _s!.current;
  Word? get _word {
    final c = _card;
    return c == null ? null : _vocab.byId(c.id);
  }

  bool get _isLearn => _card?.kind == CardKind.learn;

  void _toggleFlip() {
    final w = _word;
    if (w == null || _isLearn) return;
    final toBack = !_flipped;
    if (Motion.reduced(context)) {
      _flip.value = toBack ? 1 : 0;
    } else {
      toBack ? _flip.forward() : _flip.reverse();
    }
    setState(() {});
    final scope = AppScope.of(context);
    if (toBack && scope.settings.autoSpeakAnswer) _speak(w);
  }

  void _speak(Word w) {
    final scope = AppScope.of(context);
    scope.speech.speak(w.reading, rate: scope.settings.speechRate);
  }

  Future<void> _answer({required bool remembered}) async {
    final w = _word;
    final card = _card;
    if (w == null || card == null) return;
    if (!_isLearn && !_flipped) return;
    HapticFeedback.selectionClick();
    // Bay hẳn ra mép màn theo hướng đã chọn rồi mới sang thẻ sau.
    if (!Motion.reduced(context)) {
      final width = MediaQuery.sizeOf(context).width;
      await _drag.animateTo(
        (remembered ? 1 : -1) * width * 1.2,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeIn,
      );
    }
    if (!mounted) return;
    final progress = AppScope.of(context).progress;
    final wasStarred = progress.isStarred(w.id);
    _fc!.answer(_s!, remembered: remembered);
    setState(() {
      if (!remembered && !_isLearnCard(card) && card.repeat == 0) {
        _notYet.add(w);
      }
      if (wasStarred && !progress.isStarred(w.id)) _cleared++;
      _skipMissing();
    });
    _flip.value = 0;
    _drag.value = 0;
    final next = _word;
    if (next != null &&
        _isLearn &&
        AppScope.of(context).settings.autoSpeakAnswer) {
      _speak(next);
    }
  }

  static bool _isLearnCard(SrsCard c) => c.kind == CardKind.learn;

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_flipped && !_isLearn) return;
    _drag.value += d.delta.dx;
  }

  void _onDragEnd(DragEndDetails d) {
    if (!_flipped && !_isLearn) {
      // Chưa lật mà vuốt: coi như muốn xem mặt sau.
      if (d.primaryVelocity != null && d.primaryVelocity!.abs() > 300) {
        _toggleFlip();
      }
      return;
    }
    final v = d.primaryVelocity ?? 0;
    final dx = _drag.value;
    if (dx.abs() > _swipeDistance || v.abs() > 900) {
      // Thẻ xem trước: vuốt hướng nào cũng là "Tiếp".
      _answer(remembered: _isLearn || (dx.abs() > _swipeDistance ? dx : v) > 0);
    } else {
      _drag.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
      );
    }
  }

  void _addNew() {
    final added = _fc!.addNew(_s!);
    if (added == 0) return;
    setState(_skipMissing);
  }

  bool get _hasNewWords => newWords(
    orderedIds: [for (final w in _vocab.words) w.id],
    progressOf: AppScope.of(context).progress.of,
    count: 1,
    exclude: {for (final c in _s!.cards) c.id},
  ).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = _s;
    if (s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final w = _word;

    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 4,
          leading: IconButton(
            tooltip: 'Đóng, lần sau học tiếp',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).maybePop(s.done),
          ),
          title: const Text('Flashcard hôm nay'),
          actions: [
            if (w != null)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Center(
                  child: Text(
                    'còn ${s.remaining}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.inkSoft,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: w == null
              ? _Done(
                  session: s,
                  notYet: _notYet,
                  cleared: _cleared,
                  canAddNew: _hasNewWords,
                  onAddNew: _addNew,
                  onFinish: () => Navigator.of(context).pop(true),
                )
              : _session(c, w),
        ),
      ),
    );
  }

  String _label(SrsCard card, Word w) {
    if (card.repeat > 0) return 'Nhớ lại lần nữa';
    final p = AppScope.of(context).progress.of(w.id);
    return switch (card.kind) {
      CardKind.review => 'Ôn · mức ${p.level}',
      CardKind.relearn => 'Cần học lại',
      CardKind.learn => 'Từ mới · đọc to',
      CardKind.test => 'Từ mới · kiểm tra',
    };
  }

  Widget _session(Palette c, Word w) {
    final s = _s!;
    final card = _card!;
    // Luật "nhớ đủ 3 lần" đã bỏ: nhớ một lần là ra khỏi Cần học lại.
    const need = 0;
    final total = s.cards.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: total == 0 ? 1 : s.pos / total),
              duration: Motion.of(context, Motion.progress),
              curve: Motion.ease,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 6,
                color: c.ai,
                backgroundColor: c.sunken,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _CountPill(
                count: s.forgot,
                label: 'Chưa nhớ',
                color: c.shu,
                wash: c.shuWash,
              ),
              const Spacer(),
              _CountPill(
                count: s.remembered,
                label: 'Đã nhớ',
                color: c.matcha,
                wash: c.matchaWash,
                trailing: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            // Thẻ rộng hết bề ngang, cao tối đa 560 rồi canh giữa — không để
            // thẻ tự co theo chữ (từng thành một dải dọc hẹp trên iPhone).
            child: Center(
              child: ConstrainedBox(
                key: const ValueKey('review-card'),
                constraints: const BoxConstraints(
                  maxWidth: 520,
                  maxHeight: 560,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleFlip,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: _onDragEnd,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_flip, _drag]),
                    builder: (context, _) =>
                        _cardView(c, w, card, need, _label(card, w)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(height: 56, child: _actions(c)),
          const SizedBox(height: 8),
          Text(
            _isLearn
                ? 'Đọc to, nhớ mặt chữ rồi bấm Tiếp'
                : _flipped
                ? 'Vuốt phải: đã nhớ · Vuốt trái: chưa nhớ'
                : card.jpFront
                ? 'Nhớ nghĩa trước, rồi mới lật'
                : 'Nhớ lại chữ Nhật trước, rồi mới lật',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: c.inkFaint),
          ),
        ],
      ),
    );
  }

  Widget _cardView(Palette c, Word w, SrsCard card, int need, String label) {
    final dx = _drag.value;
    final learn = card.kind == CardKind.learn;
    final t = learn ? 0.0 : _flip.value;
    final angle = t * math.pi;
    final showBack = angle > math.pi / 2;
    // Đổ màu theo hướng vuốt: xanh khi kéo phải, đỏ khi kéo trái.
    final lean = learn ? 0.0 : (dx / _swipeDistance).clamp(-1.0, 1.0);
    final tint = lean == 0
        ? null
        : (lean > 0 ? c.matcha : c.shu).withValues(alpha: 0.14 * lean.abs());

    final Widget face;
    if (learn) {
      face = _Back(word: w, need: 0, label: label, onSpeak: () => _speak(w));
    } else if (showBack) {
      face = Transform(
        alignment: Alignment.center,
        transform: Matrix4.rotationY(math.pi),
        child: _Back(
          word: w,
          need: need,
          label: label,
          onSpeak: () => _speak(w),
        ),
      );
    } else {
      face = _Front(word: w, need: need, label: label, jp: card.jpFront);
    }

    return Transform.translate(
      offset: Offset(dx, 0),
      child: Transform.rotate(
        angle: dx / 1400,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: face,
            ),
            // Lớp màu và con dấu nằm NGOÀI phép xoay 3D, không thì ở mặt sau
            // chữ bị lật ngược như soi gương.
            if (tint != null)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tint,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Align(
                    alignment: lean > 0
                        ? Alignment.topLeft
                        : Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Opacity(
                        opacity: lean.abs(),
                        child: _Stamp(
                          text: lean > 0 ? 'ĐÃ NHỚ' : 'CHƯA NHỚ',
                          color: lean > 0 ? c.matcha : c.shu,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _actions(Palette c) {
    if (_isLearn) {
      return FilledButton.icon(
        onPressed: () => _answer(remembered: true),
        style: FilledButton.styleFrom(
          backgroundColor: c.ai,
          foregroundColor: c.onAi,
          shape: const StadiumBorder(),
          textStyle: _buttonText,
        ),
        icon: const Icon(Icons.arrow_forward_rounded),
        label: const Text('Tiếp'),
      );
    }
    if (!_flipped) {
      return FilledButton.icon(
        onPressed: _toggleFlip,
        style: FilledButton.styleFrom(
          backgroundColor: c.ai,
          foregroundColor: c.onAi,
          shape: const StadiumBorder(),
          textStyle: _buttonText,
        ),
        icon: const Icon(Icons.flip_rounded),
        label: const Text('Lật thẻ'),
      );
    }
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => _answer(remembered: false),
            style: FilledButton.styleFrom(
              backgroundColor: c.shuWash,
              foregroundColor: c.shu,
              shape: const StadiumBorder(),
              side: BorderSide(color: c.shu.withValues(alpha: 0.4)),
              textStyle: _buttonText,
            ),
            icon: const Icon(Icons.close_rounded),
            label: const Text('Chưa nhớ'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            onPressed: () => _answer(remembered: true),
            style: FilledButton.styleFrom(
              backgroundColor: c.matcha,
              foregroundColor: c.onAi,
              shape: const StadiumBorder(),
              textStyle: _buttonText,
            ),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Đã nhớ'),
          ),
        ),
      ],
    );
  }
}

/// Khung thẻ dùng chung hai mặt: nền card, bo 24, bóng nổi.
class _Face extends StatelessWidget {
  const _Face({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: c.cardBox(radius: 24),
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    );
  }
}

class _Front extends StatelessWidget {
  const _Front({
    required this.word,
    required this.need,
    required this.label,
    required this.jp,
  });

  final Word word;
  final int need;
  final String label;

  /// true: mặt trước là chữ Nhật (nhớ nghĩa); false: là nghĩa (nhớ chữ).
  final bool jp;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final kanji = word.kanji;
    return _Face(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(child: _Chip(text: label)),
              const Spacer(),
              if (need > 0) _RecallDots(need: need),
            ],
          ),
          Expanded(
            child: Center(
              child: jp
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kanji != null &&
                            kanji.isNotEmpty &&
                            kanji != word.reading)
                          Text(
                            kanji,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 22, color: c.inkSoft),
                          ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            word.reading,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w700,
                              color: c.ink,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(
                      word.meaning,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 30,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.touch_app_rounded, size: 16, color: c.inkFaint),
              const SizedBox(width: 6),
              Text(
                'Chạm để lật',
                style: TextStyle(fontSize: 13, color: c.inkFaint),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Back extends StatelessWidget {
  const _Back({
    required this.word,
    required this.need,
    required this.label,
    required this.onSpeak,
  });

  final Word word;
  final int need;
  final String label;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final kanji = word.kanji;
    return _Face(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(child: _Chip(text: '$label · Bài ${word.lesson}')),
              const Spacer(),
              IconButton.filledTonal(
                onPressed: onSpeak,
                tooltip: 'Nghe',
                style: IconButton.styleFrom(
                  backgroundColor: c.aiWash,
                  foregroundColor: c.ai,
                ),
                icon: const Icon(Icons.volume_up_rounded),
              ),
            ],
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (kanji != null &&
                    kanji.isNotEmpty &&
                    kanji != word.reading) ...[
                  Text(
                    kanji,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, color: c.inkSoft),
                  ),
                  const SizedBox(height: 4),
                ],
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    word.reading,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                ),
                if (word.romaji.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    word.romaji,
                    style: TextStyle(fontSize: 15, color: c.inkFaint),
                  ),
                ],
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.sunken,
                    borderRadius: BorderRadius.circular(Radii.control),
                  ),
                  child: Text(
                    word.meaning,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: c.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (need > 0)
            Text(
              'Đã nhớ ${WordProgress.recallTarget - need}/'
              '${WordProgress.recallTarget} lần — đủ '
              '${WordProgress.recallTarget} lần thì gỡ khỏi danh sách',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.kincha),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.aiWash,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: c.ai,
        ),
      ),
    );
  }
}

/// Ba chấm: đã nhớ được mấy lần trên tổng số lần cần nhớ.
class _RecallDots extends StatelessWidget {
  const _RecallDots({required this.need});

  final int need;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final done = WordProgress.recallTarget - need;
    return Row(
      children: [
        for (var i = 0; i < WordProgress.recallTarget; i++)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < done ? c.matcha : c.line,
            ),
          ),
      ],
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    required this.count,
    required this.label,
    required this.color,
    required this.wash,
    this.trailing = false,
  });

  final int count;
  final String label;
  final Color color, wash;
  final bool trailing;

  @override
  Widget build(BuildContext context) {
    final number = Container(
      constraints: const BoxConstraints(minWidth: 30),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: wash,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final text = Text(
      label,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
    );
    return Row(
      children: trailing
          ? [text, const SizedBox(width: 6), number]
          : [number, const SizedBox(width: 6), text],
    );
  }
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: -0.18,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 2.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 1,
        ),
      ),
    ),
  );
}

class _Done extends StatelessWidget {
  const _Done({
    required this.session,
    required this.notYet,
    required this.cleared,
    required this.canAddNew,
    required this.onAddNew,
    required this.onFinish,
  });

  final SrsSession session;
  final List<Word> notYet;
  final int cleared;
  final bool canAddNew;
  final VoidCallback onAddNew;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ok = session.remembered, ng = session.forgot;
    final total = ok + ng;
    final empty = session.cards.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        Icon(Icons.celebration_rounded, size: 56, color: c.kincha),
        const SizedBox(height: 12),
        Text(
          empty ? 'Hôm nay không có thẻ nào' : 'Xong buổi hôm nay!',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: c.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Mai mở app sẽ có buổi mới.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.inkSoft),
        ),
        if (cleared > 0) ...[
          const SizedBox(height: 6),
          Text(
            '$cleared từ đã nhớ đủ lần, được gỡ khỏi Cần học lại.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: c.inkSoft),
          ),
        ],
        if (total > 0) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _Tile(
                  value: ok,
                  label: 'Đã nhớ',
                  color: c.matcha,
                  wash: c.matchaWash,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Tile(
                  value: ng,
                  label: 'Chưa nhớ',
                  color: c.shu,
                  wash: c.shuWash,
                ),
              ),
            ],
          ),
        ],
        if (notYet.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'Vào Cần học lại, mai ôn lại',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 8),
          for (final w in notYet)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: c.cardBox(radius: Radii.row),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      w.meaning,
                      style: TextStyle(fontSize: 14.5, color: c.ink),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    w.reading,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 24),
        if (canAddNew) ...[
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: onAddNew,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Học thêm 5 từ mới'),
            ),
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: onFinish,
            style: FilledButton.styleFrom(
              backgroundColor: c.ai,
              foregroundColor: c.onAi,
              shape: const StadiumBorder(),
            ),
            child: const Text('Xong'),
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.value,
    required this.label,
    required this.color,
    required this.wash,
  });

  final int value;
  final String label;
  final Color color, wash;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      color: wash,
      borderRadius: BorderRadius.circular(Radii.card),
    ),
    child: Column(
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        Text(label, style: TextStyle(fontSize: 13, color: color)),
      ],
    ),
  );
}
