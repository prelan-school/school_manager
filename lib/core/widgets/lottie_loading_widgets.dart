import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import 'blocking_lottie_overlay.dart';

/// Standalone elevated placeholder showing the bundled Lottie animation and
/// a contextual message while a deferred route, tab, or section prepares.
class ScholaLottiePlaceholder extends StatelessWidget {
  const ScholaLottiePlaceholder({
    super.key,
    this.title = 'Loading workspace...',
    this.subtitle = 'Please wait while records load.',
    this.loaderSize = 58,
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final double loaderSize;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.96, end: 1.0),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        builder: (ctx, scale, child) => Transform.scale(
          scale: scale,
          child: child,
        ),
        child: Container(
          constraints: BoxConstraints(
            minWidth: compact ? 200 : 250,
            maxWidth: compact ? 320 : 380,
          ),
          margin: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 20 : 28,
            vertical: compact ? 18 : 24,
          ),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.36 : 0.08),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScholaLottieLoader(size: loaderSize),
              SizedBox(height: compact ? 10 : 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: compact ? 13.5 : 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: p.textPrimary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? 11.5 : 12.5,
                    fontWeight: FontWeight.w500,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Overlay that lets a page or section mount into view cleanly while locking
/// interactive controls and displaying a contextual Lottie loading card until
/// [isLoading] resolves.
class ScholaLoadingOverlay extends StatelessWidget {
  const ScholaLoadingOverlay({
    super.key,
    required this.isLoading,
    required this.child,
    this.message = 'Loading workspace data...',
    this.subtitle = 'Controls unlock automatically once data is ready.',
    this.lockInteractions = true,
    this.minHeight = 240,
    this.compact = false,
  });

  final bool isLoading;
  final Widget child;
  final String message;
  final String? subtitle;
  final bool lockInteractions;
  final double minHeight;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: isLoading ? minHeight : 0),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          AbsorbPointer(
            absorbing: isLoading && lockInteractions,
            child: AnimatedOpacity(
              opacity: isLoading ? 0.42 : 1.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: child,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !isLoading,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: isLoading
                    ? Container(
                        key: ValueKey<String>('loading_$message'),
                        decoration: BoxDecoration(
                          color: p.background.withValues(
                            alpha: p.isDark ? 0.56 : 0.62,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        alignment: Alignment.topCenter,
                        padding: EdgeInsets.only(top: compact ? 28 : 56),
                        child: ScholaLottiePlaceholder(
                          title: message,
                          subtitle: subtitle,
                          loaderSize: compact ? 48 : 58,
                          compact: compact,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable tab gate that shows a smooth Lottie loading overlay when a tab is
/// first opened or while [isDataLoading] is active, preventing stutter and
/// locking interactions until ready.
class ScholaTabLoadingGate extends StatefulWidget {
  const ScholaTabLoadingGate({
    super.key,
    required this.tabKey,
    required this.loadingMessage,
    required this.child,
    this.subtitle,
    this.isDataLoading = false,
    this.minRevealDuration = const Duration(milliseconds: 220),
    this.minHeight = 260,
  });

  final String tabKey;
  final String loadingMessage;
  final String? subtitle;
  final bool isDataLoading;
  final Duration minRevealDuration;
  final double minHeight;
  final Widget child;

  @override
  State<ScholaTabLoadingGate> createState() => _ScholaTabLoadingGateState();
}

class _ScholaTabLoadingGateState extends State<ScholaTabLoadingGate> {
  final Set<String> _revealedTabs = <String>{};
  Timer? _revealTimer;
  bool _animatingOpen = false;

  @override
  void initState() {
    super.initState();
    _triggerFirstOpenReveal(widget.tabKey);
  }

  @override
  void didUpdateWidget(covariant ScholaTabLoadingGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabKey != widget.tabKey) {
      _triggerFirstOpenReveal(widget.tabKey);
    }
  }

  void _triggerFirstOpenReveal(String key) {
    _revealTimer?.cancel();
    if (_revealedTabs.contains(key)) {
      _animatingOpen = false;
      return;
    }
    _animatingOpen = true;
    _revealTimer = Timer(widget.minRevealDuration, () {
      _revealTimer = null;
      if (!mounted) return;
      setState(() {
        _revealedTabs.add(key);
        _animatingOpen = false;
      });
    });
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveLoading = _animatingOpen || widget.isDataLoading;
    return ScholaLoadingOverlay(
      isLoading: effectiveLoading,
      message: widget.loadingMessage,
      subtitle:
          widget.subtitle ?? 'Preparing tab content and syncing records...',
      minHeight: widget.minHeight,
      compact: true,
      child: widget.child,
    );
  }
}

/// Reusable dropdown wrapper that displays an inline Lottie loader inside the
/// field while [isLoading] is true or while an optional [onBeforeOpenFetch]
/// resolves before populating and enabling selection.
class ScholaLottieDropdownField extends StatefulWidget {
  const ScholaLottieDropdownField({
    super.key,
    required this.isLoading,
    required this.child,
    this.loadingMessage = 'Loading options...',
    this.labelText,
    this.isDense = false,
    this.contentPadding,
    this.needsFetch = false,
    this.onBeforeOpenFetch,
  });

  final bool isLoading;
  final String loadingMessage;
  final String? labelText;
  final bool isDense;
  final EdgeInsetsGeometry? contentPadding;
  final bool needsFetch;
  final Future<void> Function()? onBeforeOpenFetch;
  final Widget child;

  @override
  State<ScholaLottieDropdownField> createState() =>
      _ScholaLottieDropdownFieldState();
}

class _ScholaLottieDropdownFieldState extends State<ScholaLottieDropdownField> {
  bool _fetchingOnOpen = false;

  Future<void> _handleFetchTap() async {
    if (_fetchingOnOpen || widget.onBeforeOpenFetch == null) return;
    setState(() => _fetchingOnOpen = true);
    try {
      await widget.onBeforeOpenFetch!();
    } finally {
      if (mounted) {
        setState(() => _fetchingOnOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final showLoader = widget.isLoading || _fetchingOnOpen;

    Widget content;
    if (showLoader) {
      content = InputDecorator(
        key: const ValueKey<String>('lottie_dd_loading'),
        decoration: InputDecoration(
          labelText: widget.labelText,
          isDense: widget.isDense,
          contentPadding: widget.contentPadding,
          enabled: false,
        ),
        child: Row(
          children: [
            const ScholaLottieLoader(size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.loadingMessage,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              size: 20,
              color: p.textMuted,
            ),
          ],
        ),
      );
    } else if (widget.needsFetch && widget.onBeforeOpenFetch != null) {
      content = InkWell(
        key: const ValueKey<String>('lottie_dd_fetch_trigger'),
        borderRadius: BorderRadius.circular(10),
        onTap: _handleFetchTap,
        child: IgnorePointer(
          child: widget.child,
        ),
      );
    } else {
      content = KeyedSubtree(
        key: const ValueKey<String>('lottie_dd_ready'),
        child: widget.child,
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: content,
    );
  }
}
