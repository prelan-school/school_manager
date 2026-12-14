import 'dart:async';
import 'package:flutter/scheduler.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';

/// Global reference-counted blocking state for asynchronous CRUD & workspace operations.
/// Nested calls keep the barrier active until the outermost operation finishes.
class UiBlockingController extends ChangeNotifier {
  UiBlockingController._();

  static final UiBlockingController instance = UiBlockingController._();

  final List<({int id, String message})> _stack = [];
  int _nextId = 1;

  bool get isBlocking => _stack.isNotEmpty;

  String get message =>
      _stack.isNotEmpty ? _stack.last.message : 'Processing...';

  int begin({String message = 'Syncing changes...'}) {
    final token = _nextId++;
    _stack.add((id: token, message: message));
    _safeNotify();
    return token;
  }

  void end(int token) {
    final idx = _stack.indexWhere((entry) => entry.id == token);
    if (idx >= 0) {
      _stack.removeAt(idx);
      _safeNotify();
    }
  }

  Future<T> run<T>(
    Future<T> Function() task, {
    String message = 'Saving changes...',
  }) async {
    final token = begin(message: message);
    try {
      return await task();
    } finally {
      end(token);
    }
  }

  void _safeNotify() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifyListeners();
      });
      return;
    }
    notifyListeners();
  }
}

/// Convenience helper for wrapping any asynchronous CRUD or network call with
/// the global Lottie blocking overlay.
Future<T> runBlockingOperation<T>(
  Future<T> Function() task, {
  String message = 'Saving changes...',
}) {
  return UiBlockingController.instance.run(task, message: message);
}

/// Theme-adaptive Lottie loader widget backed by bundled geometric vector JSON.
class ScholaLottieLoader extends StatelessWidget {
  const ScholaLottieLoader({
    super.key,
    this.size = 56,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final effectiveColor =
        color ?? (p.isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B));

    return SizedBox(
      width: size,
      height: size,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
        child: Lottie.asset(
          'assets/animations/schola_loader.json',
          width: size,
          height: size,
          fit: BoxFit.contain,
          repeat: true,
          errorBuilder: (context, error, stackTrace) => Center(
            child: SizedBox(
              width: size * 0.52,
              height: size * 0.52,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: effectiveColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Root-level overlay placed in `MaterialApp.router(builder: ...)` so it sits
/// above both pages and modal dialogs whenever the UI is blocked by async tasks.
class ScholaBlockingOverlay extends StatefulWidget {
  const ScholaBlockingOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<ScholaBlockingOverlay> createState() => _ScholaBlockingOverlayState();
}

class _ScholaBlockingOverlayState extends State<ScholaBlockingOverlay> {
  final UiBlockingController _controller = UiBlockingController.instance;
  Timer? _revealTimer;
  bool _showCard = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onBlockingChanged);
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _controller.removeListener(_onBlockingChanged);
    super.dispose();
  }

  void _onBlockingChanged() {
    if (!mounted) return;
    if (_controller.isBlocking) {
      if (!_showCard && _revealTimer == null) {
        // Delay visual card by 55ms so instant in-memory updates never flash,
        // while the ModalBarrier immediately blocks duplicate clicks.
        _revealTimer = Timer(const Duration(milliseconds: 55), () {
          _revealTimer = null;
          if (mounted && _controller.isBlocking) {
            setState(() => _showCard = true);
          }
        });
      }
      setState(() {});
    } else {
      _revealTimer?.cancel();
      _revealTimer = null;
      if (_showCard) {
        setState(() => _showCard = false);
      } else {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final blocking = _controller.isBlocking;
    final msg = _controller.message;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (blocking) ...[
          ModalBarrier(
            dismissible: false,
            color: _showCard
                ? (p.isDark
                    ? Colors.black.withValues(alpha: 0.58)
                    : const Color(0xFF09090B).withValues(alpha: 0.28))
                : Colors.transparent,
          ),
          if (_showCard)
            Center(
              child: Material(
                color: Colors.transparent,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.94, end: 1.0),
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  builder: (ctx, scale, child) => Transform.scale(
                    scale: scale,
                    child: child,
                  ),
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 220,
                      maxWidth: 320,
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 22,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: p.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: p.isDark ? 0.45 : 0.14,
                          ),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const ScholaLottieLoader(size: 64),
                        const SizedBox(height: 14),
                        Text(
                          msg,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Plus Jakarta Sans',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Please wait while changes complete.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Plus Jakarta Sans',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
