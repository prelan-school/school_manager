import 'package:material_ui/material_ui.dart';

/// Renders a [builder] once a Dart deferred library has loaded, caching loaded
/// module keys so revisiting a route renders synchronously without spinner flash.
class DeferredRouteView extends StatefulWidget {
  const DeferredRouteView({
    super.key,
    required this.moduleKey,
    required this.loadLibrary,
    required this.builder,
    this.loadingLabel,
  });

  final String moduleKey;
  final Future<void> Function() loadLibrary;
  final WidgetBuilder builder;
  final String? loadingLabel;

  static final Set<String> _loadedModules = <String>{};
  static final Map<String, Future<void>> _inFlightLoads =
      <String, Future<void>>{};

  static Future<void> ensureLoaded(
    String moduleKey,
    Future<void> Function() loadLibrary,
  ) {
    if (_loadedModules.contains(moduleKey)) {
      return Future<void>.value();
    }
    return _inFlightLoads.putIfAbsent(moduleKey, () async {
      try {
        await loadLibrary();
        _loadedModules.add(moduleKey);
      } finally {
        _inFlightLoads.remove(moduleKey);
      }
    });
  }

  @override
  State<DeferredRouteView> createState() => _DeferredRouteViewState();
}

class _DeferredRouteViewState extends State<DeferredRouteView> {
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (!DeferredRouteView._loadedModules.contains(widget.moduleKey)) {
      _startLoad();
    }
  }

  @override
  void didUpdateWidget(covariant DeferredRouteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moduleKey != widget.moduleKey &&
        !DeferredRouteView._loadedModules.contains(widget.moduleKey)) {
      _error = null;
      _startLoad();
    }
  }

  Future<void> _startLoad() async {
    try {
      await DeferredRouteView.ensureLoaded(
        widget.moduleKey,
        widget.loadLibrary,
      );
      if (mounted) {
        setState(() {
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DeferredRouteView._loadedModules.contains(widget.moduleKey)) {
      return widget.builder(context);
    }

    final cs = Theme.of(context).colorScheme;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 32, color: cs.error),
              const SizedBox(height: 12),
              Text(
                'Could not load this module.',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Check your connection and retry.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  setState(() => _error = null);
                  _startLoad();
                },
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            if (widget.loadingLabel != null) ...[
              const SizedBox(height: 12),
              Text(
                widget.loadingLabel!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Ensures a deferred library is loaded before invoking [action] with a
/// mounted-check on [context].
Future<void> runDeferredAction(
  BuildContext context, {
  required String moduleKey,
  required Future<void> Function() loadLibrary,
  required void Function(BuildContext mountedContext) action,
}) async {
  await DeferredRouteView.ensureLoaded(moduleKey, loadLibrary);
  if (!context.mounted) return;
  action(context);
}
