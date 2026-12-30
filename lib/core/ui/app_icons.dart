import 'package:material_ui/material_ui.dart';

/// Semantic icon descriptor for Schola's centralized icon abstraction.
///
/// Renders crisp, rounded-stroke (`1.75px` optical default) 24x24 vector icons
/// directly on Flutter's canvas so navigation menus never suffer from cached
/// or tree-shaken Material icon font mismatches on web deploys.
///
/// To swap the underlying pack to `package:hugeicons` later, update only the
/// painter mapping in this file — callers throughout the app stay unchanged.
enum AppIconGlyph {
  home,
  timetable,
  register,
  announcements,
  learners,
  diary,
  assessments,
  stationery,
  documents,
  schemes,
  lessons,
  coverage,
  classrooms,
  families,
  fees,
  setup,
  users,
  customFields,
  school,
  menu,
  sidebar,
  sidebarOpen,
  search,
  bolt,
  settings,
  moreVertical,
  chevronRight,
  chevronDown,
  chevronUp,
  close,
  logout,
  sun,
  moon,
  key,
  download,
  bookOpen,
  userOff,
  eventBusy,
  userAdd,
  grid,
}

@immutable
class AppIconData {
  const AppIconData(
    this.glyph, {
    required this.fallbackMaterial,
  });

  final AppIconGlyph glyph;

  /// Universally cached Material icon fallback for legacy widgets that strictly
  /// require an `IconData` instance.
  final IconData fallbackMaterial;
}

/// Centralized semantic icon registry for Schola.
abstract final class AppIcons {
  // Primary navigation
  static const home = AppIconData(
    AppIconGlyph.home,
    fallbackMaterial: Icons.home_outlined,
  );
  static const timetable = AppIconData(
    AppIconGlyph.timetable,
    fallbackMaterial: Icons.schedule_outlined,
  );
  static const register = AppIconData(
    AppIconGlyph.register,
    fallbackMaterial: Icons.fact_check_outlined,
  );
  static const announcements = AppIconData(
    AppIconGlyph.announcements,
    fallbackMaterial: Icons.campaign_outlined,
  );
  static const learners = AppIconData(
    AppIconGlyph.learners,
    fallbackMaterial: Icons.people_outline,
  );
  static const diary = AppIconData(
    AppIconGlyph.diary,
    fallbackMaterial: Icons.book_outlined,
  );
  static const assessments = AppIconData(
    AppIconGlyph.assessments,
    fallbackMaterial: Icons.fact_check_outlined,
  );
  static const stationery = AppIconData(
    AppIconGlyph.stationery,
    fallbackMaterial: Icons.menu_book_outlined,
  );
  // Replaces deferred-only `folder_shared_outlined` which rendered blank on
  // cached web font subsets.
  static const documents = AppIconData(
    AppIconGlyph.documents,
    fallbackMaterial: Icons.description_outlined,
  );
  static const schemes = AppIconData(
    AppIconGlyph.schemes,
    fallbackMaterial: Icons.account_tree_outlined,
  );
  static const lessons = AppIconData(
    AppIconGlyph.lessons,
    fallbackMaterial: Icons.edit_calendar_outlined,
  );
  static const coverage = AppIconData(
    AppIconGlyph.coverage,
    fallbackMaterial: Icons.analytics_outlined,
  );
  static const classrooms = AppIconData(
    AppIconGlyph.classrooms,
    fallbackMaterial: Icons.class_outlined,
  );
  static const families = AppIconData(
    AppIconGlyph.families,
    fallbackMaterial: Icons.family_restroom_outlined,
  );
  // Replaces deferred-only `payments_outlined` fallback with a universally
  // present glyph while rendering crisp vector paths via AppIcon.
  static const fees = AppIconData(
    AppIconGlyph.fees,
    fallbackMaterial: Icons.account_balance_wallet_outlined,
  );
  static const setup = AppIconData(
    AppIconGlyph.setup,
    fallbackMaterial: Icons.settings_outlined,
  );
  static const users = AppIconData(
    AppIconGlyph.users,
    fallbackMaterial: Icons.manage_accounts_outlined,
  );
  static const customFields = AppIconData(
    AppIconGlyph.customFields,
    fallbackMaterial: Icons.tune_outlined,
  );

  // Shell, top bar & quick actions
  static const school = AppIconData(
    AppIconGlyph.school,
    fallbackMaterial: Icons.school_outlined,
  );
  static const menu = AppIconData(
    AppIconGlyph.menu,
    fallbackMaterial: Icons.menu,
  );
  static const sidebar = AppIconData(
    AppIconGlyph.sidebar,
    fallbackMaterial: Icons.view_sidebar_outlined,
  );
  static const sidebarOpen = AppIconData(
    AppIconGlyph.sidebarOpen,
    fallbackMaterial: Icons.menu_open,
  );
  static const search = AppIconData(
    AppIconGlyph.search,
    fallbackMaterial: Icons.search,
  );
  static const bolt = AppIconData(
    AppIconGlyph.bolt,
    fallbackMaterial: Icons.bolt_outlined,
  );
  static const settings = AppIconData(
    AppIconGlyph.settings,
    fallbackMaterial: Icons.settings_outlined,
  );
  static const moreVertical = AppIconData(
    AppIconGlyph.moreVertical,
    fallbackMaterial: Icons.more_vert,
  );
  static const chevronRight = AppIconData(
    AppIconGlyph.chevronRight,
    fallbackMaterial: Icons.chevron_right,
  );
  static const chevronDown = AppIconData(
    AppIconGlyph.chevronDown,
    fallbackMaterial: Icons.keyboard_arrow_down,
  );
  static const chevronUp = AppIconData(
    AppIconGlyph.chevronUp,
    fallbackMaterial: Icons.keyboard_arrow_up,
  );
  static const close = AppIconData(
    AppIconGlyph.close,
    fallbackMaterial: Icons.close,
  );
  static const logout = AppIconData(
    AppIconGlyph.logout,
    fallbackMaterial: Icons.logout_outlined,
  );
  static const sun = AppIconData(
    AppIconGlyph.sun,
    fallbackMaterial: Icons.light_mode_outlined,
  );
  static const moon = AppIconData(
    AppIconGlyph.moon,
    fallbackMaterial: Icons.dark_mode_outlined,
  );
  static const key = AppIconData(
    AppIconGlyph.key,
    fallbackMaterial: Icons.key_outlined,
  );
  static const download = AppIconData(
    AppIconGlyph.download,
    fallbackMaterial: Icons.download_outlined,
  );
  static const bookOpen = AppIconData(
    AppIconGlyph.bookOpen,
    fallbackMaterial: Icons.menu_book_outlined,
  );
  static const userOff = AppIconData(
    AppIconGlyph.userOff,
    fallbackMaterial: Icons.person_off_outlined,
  );
  static const eventBusy = AppIconData(
    AppIconGlyph.eventBusy,
    fallbackMaterial: Icons.event_busy_outlined,
  );
  static const userAdd = AppIconData(
    AppIconGlyph.userAdd,
    fallbackMaterial: Icons.person_add_outlined,
  );
  static const grid = AppIconData(
    AppIconGlyph.grid,
    fallbackMaterial: Icons.grid_view_outlined,
  );
}

/// Theme-aware rounded-stroke vector icon tuned to Schola's Plus Jakarta Sans
/// typography and light/dark `ScholaPalette`.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = 18,
    this.color,
    this.strokeWidth,
  });

  final AppIconData icon;
  final double size;
  final Color? color;
  final double? strokeWidth;

  double _opticalStroke(double s) {
    if (strokeWidth != null) return strokeWidth!;
    if (s <= 14) return 1.65;
    if (s >= 24) return 1.5;
    return 1.75;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ?? IconTheme.of(context).color ?? const Color(0xFF475569);
    final effectiveStroke = _opticalStroke(size);
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _AppIconPainter(
            glyph: icon.glyph,
            color: effectiveColor,
            strokeWidth: effectiveStroke,
          ),
        ),
      ),
    );
  }
}

class _AppIconPainter extends CustomPainter {
  const _AppIconPainter({
    required this.glyph,
    required this.color,
    required this.strokeWidth,
  });

  final AppIconGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24.0;
    canvas.save();
    canvas.scale(scale, scale);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (glyph) {
      case AppIconGlyph.home:
        final roof = Path()
          ..moveTo(3.5, 10.5)
          ..lineTo(12, 3.5)
          ..lineTo(20.5, 10.5);
        canvas.drawPath(roof, paint);
        final body = Path()
          ..moveTo(5.5, 9.5)
          ..lineTo(5.5, 19.5)
          ..quadraticBezierTo(5.5, 20.5, 6.5, 20.5)
          ..lineTo(17.5, 20.5)
          ..quadraticBezierTo(18.5, 20.5, 18.5, 19.5)
          ..lineTo(18.5, 9.5);
        canvas.drawPath(body, paint);
        final door = Path()
          ..moveTo(10, 20.5)
          ..lineTo(10, 15.2)
          ..quadraticBezierTo(10, 14.2, 11, 14.2)
          ..lineTo(13, 14.2)
          ..quadraticBezierTo(14, 14.2, 14, 15.2)
          ..lineTo(14, 20.5);
        canvas.drawPath(door, paint);

      case AppIconGlyph.timetable:
        canvas.drawCircle(const Offset(12, 12), 8.5, paint);
        final hands = Path()
          ..moveTo(12, 7.5)
          ..lineTo(12, 12.2)
          ..lineTo(15.2, 14);
        canvas.drawPath(hands, paint);

      case AppIconGlyph.register:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 3.5, 16, 17),
            const Radius.circular(3.5),
          ),
          paint,
        );
        final check1 = Path()
          ..moveTo(7.5, 9.5)
          ..lineTo(9, 11)
          ..lineTo(11.5, 8);
        canvas.drawPath(check1, paint);
        canvas.drawLine(const Offset(14, 9.5), const Offset(16.8, 9.5), paint);
        final check2 = Path()
          ..moveTo(7.5, 15)
          ..lineTo(9, 16.5)
          ..lineTo(11.5, 13.5);
        canvas.drawPath(check2, paint);
        canvas.drawLine(const Offset(14, 15), const Offset(16.8, 15), paint);

      case AppIconGlyph.announcements:
        final horn = Path()
          ..moveTo(4.5, 10)
          ..lineTo(9.5, 10)
          ..lineTo(17, 5.5)
          ..lineTo(17, 17.5)
          ..lineTo(9.5, 13)
          ..lineTo(4.5, 13)
          ..close();
        canvas.drawPath(horn, paint);
        canvas.drawLine(const Offset(8, 13), const Offset(9.2, 18.5), paint);
        final wave = Path()
          ..moveTo(19.8, 9.2)
          ..quadraticBezierTo(21.2, 11.5, 19.8, 13.8);
        canvas.drawPath(wave, paint);

      case AppIconGlyph.learners:
        canvas.drawCircle(const Offset(9.5, 8.5), 3.2, paint);
        final body1 = Path()
          ..moveTo(3.8, 19.2)
          ..quadraticBezierTo(3.8, 14.5, 9.5, 14.5)
          ..quadraticBezierTo(15.2, 14.5, 15.2, 19.2);
        canvas.drawPath(body1, paint);
        canvas.drawCircle(const Offset(16.2, 9.2), 2.3, paint);
        final body2 = Path()
          ..moveTo(16.5, 14.6)
          ..quadraticBezierTo(20.2, 14.9, 20.2, 18.8);
        canvas.drawPath(body2, paint);

      case AppIconGlyph.diary:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 3.5, 14, 17),
            const Radius.circular(3),
          ),
          paint,
        );
        canvas.drawLine(const Offset(9, 3.5), const Offset(9, 20.5), paint);
        canvas.drawLine(const Offset(12, 8.5), const Offset(16, 8.5), paint);
        canvas.drawLine(const Offset(12, 12), const Offset(16, 12), paint);

      case AppIconGlyph.assessments:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4.5, 3.5, 15, 17),
            const Radius.circular(3.5),
          ),
          paint,
        );
        canvas.drawLine(const Offset(8.5, 8.5), const Offset(15.5, 8.5), paint);
        canvas.drawLine(const Offset(8.5, 12), const Offset(12.2, 12), paint);
        final check = Path()
          ..moveTo(12.2, 16)
          ..lineTo(14, 17.7)
          ..lineTo(16.8, 14.5);
        canvas.drawPath(check, paint);

      case AppIconGlyph.stationery:
      case AppIconGlyph.bookOpen:
        final left = Path()
          ..moveTo(12, 6.5)
          ..quadraticBezierTo(8.5, 4.5, 3.5, 6)
          ..lineTo(3.5, 18.5)
          ..quadraticBezierTo(8.5, 17, 12, 19);
        canvas.drawPath(left, paint);
        final right = Path()
          ..moveTo(12, 6.5)
          ..quadraticBezierTo(15.5, 4.5, 20.5, 6)
          ..lineTo(20.5, 18.5)
          ..quadraticBezierTo(15.5, 17, 12, 19);
        canvas.drawPath(right, paint);
        canvas.drawLine(const Offset(12, 6.5), const Offset(12, 19), paint);

      case AppIconGlyph.documents:
        final folder = Path()
          ..moveTo(3.5, 7)
          ..quadraticBezierTo(3.5, 5.2, 5.3, 5.2)
          ..lineTo(9.4, 5.2)
          ..lineTo(11.4, 7.6)
          ..lineTo(18.7, 7.6)
          ..quadraticBezierTo(20.5, 7.6, 20.5, 9.4)
          ..lineTo(20.5, 17.2)
          ..quadraticBezierTo(20.5, 19, 18.7, 19)
          ..lineTo(5.3, 19)
          ..quadraticBezierTo(3.5, 19, 3.5, 17.2)
          ..close();
        canvas.drawPath(folder, paint);
        canvas.drawLine(const Offset(8.5, 13.5), const Offset(15.5, 13.5), paint);

      case AppIconGlyph.schemes:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 4, 5.5, 4.5),
            const Radius.circular(1.5),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 5.5, 5.5, 4.5),
            const Radius.circular(1.5),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 14, 5.5, 4.5),
            const Radius.circular(1.5),
          ),
          paint,
        );
        final branch = Path()
          ..moveTo(6.2, 8.5)
          ..lineTo(6.2, 16.2)
          ..lineTo(15, 16.2)
          ..moveTo(6.2, 11.2)
          ..lineTo(11.5, 11.2)
          ..lineTo(11.5, 7.8)
          ..lineTo(15, 7.8);
        canvas.drawPath(branch, paint);

      case AppIconGlyph.lessons:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 5.5, 17, 15),
            const Radius.circular(3.5),
          ),
          paint,
        );
        canvas.drawLine(const Offset(8, 3.5), const Offset(8, 7), paint);
        canvas.drawLine(const Offset(16, 3.5), const Offset(16, 7), paint);
        canvas.drawLine(const Offset(3.5, 10), const Offset(20.5, 10), paint);
        canvas.drawLine(const Offset(8.5, 14.5), const Offset(13.5, 14.5), paint);

      case AppIconGlyph.coverage:
        canvas.drawLine(const Offset(4, 19.5), const Offset(20, 19.5), paint);
        canvas.drawLine(const Offset(7, 19.5), const Offset(7, 13.5), paint);
        canvas.drawLine(const Offset(12, 19.5), const Offset(12, 8.5), paint);
        canvas.drawLine(const Offset(17, 19.5), const Offset(17, 11.5), paint);
        final trend = Path()
          ..moveTo(6.5, 10)
          ..lineTo(12, 5.2)
          ..lineTo(17.5, 8);
        canvas.drawPath(trend, paint);

      case AppIconGlyph.classrooms:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 4.5, 17, 12),
            const Radius.circular(2.8),
          ),
          paint,
        );
        canvas.drawLine(const Offset(8, 19.8), const Offset(16, 19.8), paint);
        canvas.drawLine(const Offset(12, 16.5), const Offset(12, 19.8), paint);
        canvas.drawLine(const Offset(7.5, 9), const Offset(13.5, 9), paint);
        canvas.drawLine(const Offset(7.5, 12.2), const Offset(11.5, 12.2), paint);

      case AppIconGlyph.families:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4.5, 4.5, 15, 12),
            const Radius.circular(3.2),
          ),
          paint,
        );
        canvas.drawLine(const Offset(4.5, 10.5), const Offset(19.5, 10.5), paint);
        canvas.drawCircle(const Offset(8.5, 13.7), 1, fillPaint);
        canvas.drawCircle(const Offset(15.5, 13.7), 1, fillPaint);
        canvas.drawLine(const Offset(7, 16.5), const Offset(7, 19.5), paint);
        canvas.drawLine(const Offset(17, 16.5), const Offset(17, 19.5), paint);

      case AppIconGlyph.fees:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 5.5, 17, 13.5),
            const Radius.circular(3.2),
          ),
          paint,
        );
        final flap = Path()
          ..moveTo(20.5, 10.2)
          ..lineTo(15.5, 10.2)
          ..quadraticBezierTo(14, 10.2, 14, 12)
          ..quadraticBezierTo(14, 13.8, 15.5, 13.8)
          ..lineTo(20.5, 13.8);
        canvas.drawPath(flap, paint);
        canvas.drawCircle(const Offset(16.6, 12), 0.85, fillPaint);

      case AppIconGlyph.setup:
      case AppIconGlyph.settings:
        canvas.drawCircle(const Offset(12, 12), 3.1, paint);
        final ring = Path()
          ..moveTo(12, 3.8)
          ..lineTo(12, 5.6)
          ..moveTo(12, 18.4)
          ..lineTo(12, 20.2)
          ..moveTo(3.8, 12)
          ..lineTo(5.6, 12)
          ..moveTo(18.4, 12)
          ..lineTo(20.2, 12)
          ..moveTo(6.2, 6.2)
          ..lineTo(7.5, 7.5)
          ..moveTo(16.5, 16.5)
          ..lineTo(17.8, 17.8)
          ..moveTo(17.8, 6.2)
          ..lineTo(16.5, 7.5)
          ..moveTo(7.5, 16.5)
          ..lineTo(6.2, 17.8);
        canvas.drawPath(ring, paint);
        canvas.drawCircle(const Offset(12, 12), 6.4, paint);

      case AppIconGlyph.users:
        canvas.drawCircle(const Offset(10, 8.2), 3.2, paint);
        final uBody = Path()
          ..moveTo(4, 19.2)
          ..quadraticBezierTo(4, 14.5, 10, 14.5)
          ..quadraticBezierTo(13, 14.5, 14.6, 15.9);
        canvas.drawPath(uBody, paint);
        final shield = Path()
          ..moveTo(17.5, 11.8)
          ..lineTo(20.5, 13.1)
          ..lineTo(20.5, 16.1)
          ..quadraticBezierTo(20.5, 18.8, 17.5, 20)
          ..quadraticBezierTo(14.5, 18.8, 14.5, 16.1)
          ..lineTo(14.5, 13.1)
          ..close();
        canvas.drawPath(shield, paint);

      case AppIconGlyph.customFields:
        canvas.drawLine(const Offset(4, 7.5), const Offset(20, 7.5), paint);
        canvas.drawLine(const Offset(4, 16.5), const Offset(20, 16.5), paint);
        canvas.drawLine(const Offset(4, 12), const Offset(20, 12), paint);
        canvas.drawCircle(const Offset(9, 7.5), 2, fillPaint);
        canvas.drawCircle(const Offset(15.5, 12), 2, fillPaint);
        canvas.drawCircle(const Offset(10.5, 16.5), 2, fillPaint);

      case AppIconGlyph.school:
        final cap = Path()
          ..moveTo(12, 4.5)
          ..lineTo(21, 9)
          ..lineTo(12, 13.5)
          ..lineTo(3, 9)
          ..close();
        canvas.drawPath(cap, paint);
        final base = Path()
          ..moveTo(6.5, 11.2)
          ..lineTo(6.5, 16.2)
          ..quadraticBezierTo(12, 19.6, 17.5, 16.2)
          ..lineTo(17.5, 11.2);
        canvas.drawPath(base, paint);
        canvas.drawLine(const Offset(20.5, 9.5), const Offset(20.5, 15.2), paint);

      case AppIconGlyph.menu:
        canvas.drawLine(const Offset(4.5, 7), const Offset(19.5, 7), paint);
        canvas.drawLine(const Offset(4.5, 12), const Offset(19.5, 12), paint);
        canvas.drawLine(const Offset(4.5, 17), const Offset(19.5, 17), paint);

      case AppIconGlyph.sidebar:
      case AppIconGlyph.sidebarOpen:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 4.5, 17, 15),
            const Radius.circular(3.2),
          ),
          paint,
        );
        canvas.drawLine(const Offset(9.2, 4.5), const Offset(9.2, 19.5), paint);
        if (glyph == AppIconGlyph.sidebarOpen) {
          final arr = Path()
            ..moveTo(15.8, 9.8)
            ..lineTo(13.2, 12)
            ..lineTo(15.8, 14.2);
          canvas.drawPath(arr, paint);
        }

      case AppIconGlyph.search:
        canvas.drawCircle(const Offset(10.8, 10.8), 6.5, paint);
        canvas.drawLine(const Offset(15.6, 15.6), const Offset(19.8, 19.8), paint);

      case AppIconGlyph.bolt:
        final zap = Path()
          ..moveTo(13.2, 3.5)
          ..lineTo(6.2, 13)
          ..lineTo(11.6, 13)
          ..lineTo(10.8, 20.5)
          ..lineTo(17.8, 11)
          ..lineTo(12.4, 11)
          ..close();
        canvas.drawPath(zap, paint);

      case AppIconGlyph.moreVertical:
        canvas.drawCircle(const Offset(12, 6.2), 1.35, fillPaint);
        canvas.drawCircle(const Offset(12, 12), 1.35, fillPaint);
        canvas.drawCircle(const Offset(12, 17.8), 1.35, fillPaint);

      case AppIconGlyph.chevronRight:
        final p = Path()
          ..moveTo(9.5, 6.5)
          ..lineTo(15, 12)
          ..lineTo(9.5, 17.5);
        canvas.drawPath(p, paint);

      case AppIconGlyph.chevronDown:
        final p = Path()
          ..moveTo(6.5, 9.5)
          ..lineTo(12, 15)
          ..lineTo(17.5, 9.5);
        canvas.drawPath(p, paint);

      case AppIconGlyph.chevronUp:
        final p = Path()
          ..moveTo(6.5, 14.5)
          ..lineTo(12, 9)
          ..lineTo(17.5, 14.5);
        canvas.drawPath(p, paint);

      case AppIconGlyph.close:
        canvas.drawLine(const Offset(6.5, 6.5), const Offset(17.5, 17.5), paint);
        canvas.drawLine(const Offset(17.5, 6.5), const Offset(6.5, 17.5), paint);

      case AppIconGlyph.logout:
        final frame = Path()
          ..moveTo(14.5, 4.5)
          ..lineTo(6.5, 4.5)
          ..quadraticBezierTo(4.5, 4.5, 4.5, 6.5)
          ..lineTo(4.5, 17.5)
          ..quadraticBezierTo(4.5, 19.5, 6.5, 19.5)
          ..lineTo(14.5, 19.5);
        canvas.drawPath(frame, paint);
        final out = Path()
          ..moveTo(10, 12)
          ..lineTo(19.5, 12)
          ..moveTo(16.2, 8.5)
          ..lineTo(19.8, 12)
          ..lineTo(16.2, 15.5);
        canvas.drawPath(out, paint);

      case AppIconGlyph.sun:
        canvas.drawCircle(const Offset(12, 12), 4.2, paint);
        final rays = Path()
          ..moveTo(12, 3.2)
          ..lineTo(12, 5.2)
          ..moveTo(12, 18.8)
          ..lineTo(12, 20.8)
          ..moveTo(3.2, 12)
          ..lineTo(5.2, 12)
          ..moveTo(18.8, 12)
          ..lineTo(20.8, 12)
          ..moveTo(5.8, 5.8)
          ..lineTo(7.2, 7.2)
          ..moveTo(16.8, 16.8)
          ..lineTo(18.2, 18.2)
          ..moveTo(18.2, 5.8)
          ..lineTo(16.8, 7.2)
          ..moveTo(7.2, 16.8)
          ..lineTo(5.8, 18.2);
        canvas.drawPath(rays, paint);

      case AppIconGlyph.moon:
        final crescent = Path()
          ..moveTo(18.8, 14.5)
          ..arcToPoint(
            const Offset(9.5, 5.2),
            radius: const Radius.circular(8.2),
            clockwise: false,
          )
          ..arcToPoint(
            const Offset(18.8, 14.5),
            radius: const Radius.circular(8.5),
            clockwise: true,
          )
          ..close();
        canvas.drawPath(crescent, paint);

      case AppIconGlyph.key:
        canvas.drawCircle(const Offset(8.5, 13.5), 4.2, paint);
        final stem = Path()
          ..moveTo(11.6, 10.6)
          ..lineTo(19.5, 4.5)
          ..moveTo(16.5, 6.8)
          ..lineTo(18.8, 9.2);
        canvas.drawPath(stem, paint);

      case AppIconGlyph.download:
        final tray = Path()
          ..moveTo(4.5, 15.5)
          ..lineTo(4.5, 18)
          ..quadraticBezierTo(4.5, 19.5, 6, 19.5)
          ..lineTo(18, 19.5)
          ..quadraticBezierTo(19.5, 19.5, 19.5, 18)
          ..lineTo(19.5, 15.5);
        canvas.drawPath(tray, paint);
        final arrow = Path()
          ..moveTo(12, 4.5)
          ..lineTo(12, 14.8)
          ..moveTo(8, 11)
          ..lineTo(12, 15)
          ..lineTo(16, 11);
        canvas.drawPath(arrow, paint);

      case AppIconGlyph.userOff:
        canvas.drawCircle(const Offset(9.5, 8.2), 3.3, paint);
        final body = Path()
          ..moveTo(3.8, 19.2)
          ..quadraticBezierTo(3.8, 14.5, 9.5, 14.5)
          ..quadraticBezierTo(12.8, 14.5, 14.4, 16);
        canvas.drawPath(body, paint);
        canvas.drawLine(const Offset(15.2, 11.2), const Offset(20.2, 16.2), paint);
        canvas.drawLine(const Offset(20.2, 11.2), const Offset(15.2, 16.2), paint);

      case AppIconGlyph.eventBusy:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 5.5, 17, 15),
            const Radius.circular(3.5),
          ),
          paint,
        );
        canvas.drawLine(const Offset(8, 3.5), const Offset(8, 7), paint);
        canvas.drawLine(const Offset(16, 3.5), const Offset(16, 7), paint);
        canvas.drawLine(const Offset(3.5, 10), const Offset(20.5, 10), paint);
        canvas.drawLine(const Offset(9.5, 13.2), const Offset(14.5, 17.8), paint);
        canvas.drawLine(const Offset(14.5, 13.2), const Offset(9.5, 17.8), paint);

      case AppIconGlyph.userAdd:
        canvas.drawCircle(const Offset(9.5, 8.2), 3.3, paint);
        final body = Path()
          ..moveTo(3.8, 19.2)
          ..quadraticBezierTo(3.8, 14.5, 9.5, 14.5)
          ..quadraticBezierTo(12.6, 14.5, 14.2, 15.8);
        canvas.drawPath(body, paint);
        canvas.drawLine(const Offset(17.8, 10.5), const Offset(17.8, 16.5), paint);
        canvas.drawLine(const Offset(14.8, 13.5), const Offset(20.8, 13.5), paint);

      case AppIconGlyph.grid:
        for (final rect in const [
          Rect.fromLTWH(4, 4, 6.8, 6.8),
          Rect.fromLTWH(13.2, 4, 6.8, 6.8),
          Rect.fromLTWH(4, 13.2, 6.8, 6.8),
          Rect.fromLTWH(13.2, 13.2, 6.8, 6.8),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(2)),
            paint,
          );
        }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AppIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth;
}
