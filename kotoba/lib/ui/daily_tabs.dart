import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/review_schedule.dart';
import '../data/srs.dart';
import '../theme.dart';
import 'daily_plan_screen.dart';
import 'daily_study_screen.dart';
import 'exam_list.dart';
import 'quiz_screen.dart';
import 'review_flashcard_screen.dart';

/// Tab Từ vựng: Học ngay · Lịch tuần · Luyện tập · Thi thử.
///
/// Luyện tập (trước là tab riêng ở thanh dưới) gộp vào đây vì cùng là ôn từ;
/// Thi thử vốn nằm trong Luyện tập nên đi theo.
class DailyTabs extends StatefulWidget {
  const DailyTabs({super.key});

  static const int tabStudy = 0;
  static const int tabPlan = 1;
  static const int tabPractice = 2;
  static const int tabExam = 3;

  /// Khoá để chỗ khác (màn trống của Trang chủ) nhảy thẳng vào một tab con.
  static final GlobalKey<DailyTabsState> globalKey =
      GlobalKey<DailyTabsState>();

  static void select(int index) => globalKey.currentState?.select(index);

  @override
  State<DailyTabs> createState() => DailyTabsState();
}

class DailyTabsState extends State<DailyTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  void select(int index) => _tabs.animateTo(index);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Text('Từ vựng'),
        actions: const [FlashcardButton(), SizedBox(width: 12)],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // Bốn tab con phải vừa một màn iPhone SE ở cỡ chữ thường: bỏ khoảng
          // chừa 52dp mặc định bên trái và thu lề mỗi tab.
          padding: const EdgeInsets.only(left: 8),
          labelPadding: const EdgeInsets.symmetric(horizontal: 12),
          labelColor: c.ai,
          unselectedLabelColor: c.inkFaint,
          indicatorColor: c.ai,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: c.line,
          labelStyle: const TextStyle(
            fontFamily: bundledFontFamily,
            fontFamilyFallback: bundledFontFallback,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: bundledFontFamily,
            fontFamilyFallback: bundledFontFallback,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          tabs: const [
            Tab(text: 'Học ngay'),
            Tab(text: 'Lịch tuần'),
            Tab(text: 'Luyện tập'),
            Tab(text: 'Thi thử'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        // Vuốt ngang trong khung viết không được lật sang tab khác.
        physics: const NeverScrollableScrollPhysics(),
        children: const [
          DailyStudyScreen(),
          DailyPlanScreen(),
          QuizScreen(embedded: true),
          ExamList(),
        ],
      ),
    );
  }
}

/// Nút mở flashcard hôm nay bất cứ lúc nào; huy hiệu = số thẻ còn lại.
///
/// Chỉ ĐỌC buổi đã lưu (không xếp buổi mới trong lúc dựng giao diện); chưa
/// có buổi hôm nay thì không hiện số, bấm vào màn flashcard sẽ tự xếp.
class FlashcardButton extends StatelessWidget {
  const FlashcardButton({super.key, this.now});

  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final c = context.c;
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final today = dayKey((now ?? DateTime.now)());
        final s = SrsSession.fromJson(scope.settings.srsSession);
        final left = s != null && s.day == today ? s.remaining : null;
        final done = left == 0;
        return Badge(
          isLabelVisible: left != null && left > 0,
          label: Text('$left'),
          backgroundColor: c.shu,
          child: FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<bool>(
                fullscreenDialog: true,
                builder: (_) => ReviewFlashcardScreen(now: now),
              ),
            ),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              // Nút của theme đòi rộng hết cỡ: trong hàng actions phải tự co.
              minimumSize: const Size(0, 36),
              backgroundColor: done ? c.matchaWash : c.aiWash,
              foregroundColor: done ? c.matcha : c.ai,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            icon: Icon(
              done ? Icons.check_circle_rounded : Icons.style_rounded,
              size: 18,
            ),
            label: const Text('Flashcard'),
          ),
        );
      },
    );
  }
}
