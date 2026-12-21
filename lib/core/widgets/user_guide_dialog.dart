import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../docs/schola_user_guide.dart';
import '../platform/web_io.dart';
import 'action_feedback.dart';

/// Opens an interactive manual-style User Guide dialog with role filtering,
/// searchable Table of Contents, subsection jump chips, and one-click Web HTML
/// or PDF export.
Future<void> showScholaUserGuideDialog(
  BuildContext context, {
  String? initialSectionId,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) =>
        _ScholaUserGuideDialog(initialSectionId: initialSectionId),
  );
}

enum _GuideRoleFilter {
  all('All'),
  admin('Admins'),
  teacher('Teachers'),
  parent('Parents');

  const _GuideRoleFilter(this.label);
  final String label;
}

class _ScholaUserGuideDialog extends StatefulWidget {
  const _ScholaUserGuideDialog({this.initialSectionId});

  final String? initialSectionId;

  @override
  State<_ScholaUserGuideDialog> createState() => _ScholaUserGuideDialogState();
}

class _ScholaUserGuideDialogState extends State<_ScholaUserGuideDialog> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _subsectionKeys = {};

  // Null means the user is viewing the Table of Contents cover/index view.
  String? _activeSectionId;
  _GuideRoleFilter _roleFilter = _GuideRoleFilter.all;

  @override
  void initState() {
    super.initState();
    if (widget.initialSectionId != null &&
        scholaUserGuideSections.any((s) => s.id == widget.initialSectionId)) {
      _activeSectionId = widget.initialSectionId;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  GlobalKey _keyForSubsection(String id) {
    return _subsectionKeys.putIfAbsent(id, () => GlobalKey());
  }

  void _selectSection(String? sectionId) {
    setState(() {
      _activeSectionId = sectionId;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  void _jumpToSubsection(String subId) {
    final key = _subsectionKeys[subId];
    final targetCtx = key?.currentContext;
    if (targetCtx == null) return;
    Scrollable.ensureVisible(
      targetCtx,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  bool _matchesRole(GuideSection sec) {
    if (_roleFilter == _GuideRoleFilter.all) return true;
    final lower = sec.audience.toLowerCase();
    if (lower == 'all users') return true;
    return switch (_roleFilter) {
      _GuideRoleFilter.all => true,
      _GuideRoleFilter.admin => lower.contains('admin'),
      _GuideRoleFilter.teacher => lower.contains('teacher'),
      _GuideRoleFilter.parent =>
        lower.contains('parent') || lower.contains('guardian'),
    };
  }

  List<GuideSection> _filteredSections(String query) {
    final q = query.trim().toLowerCase();
    return scholaUserGuideSections.where((sec) {
      if (!_matchesRole(sec)) return false;
      if (q.isEmpty) return true;
      if (sec.title.toLowerCase().contains(q) ||
          sec.audience.toLowerCase().contains(q) ||
          sec.summary.toLowerCase().contains(q) ||
          (sec.pathHint?.toLowerCase().contains(q) ?? false)) {
        return true;
      }
      for (final sub in sec.subsections) {
        if (sub.title.toLowerCase().contains(q) ||
            sub.summary.toLowerCase().contains(q) ||
            sub.steps.any((s) => s.toLowerCase().contains(q)) ||
            sub.bullets.any((b) => b.toLowerCase().contains(q))) {
          return true;
        }
      }
      if (sec.table != null) {
        if ((sec.table!.caption?.toLowerCase().contains(q) ?? false) ||
            sec.table!.headers.any((h) => h.toLowerCase().contains(q))) {
          return true;
        }
        for (final row in sec.table!.rows) {
          if (row.any((cell) => cell.toLowerCase().contains(q))) {
            return true;
          }
        }
      }
      if (sec.callout != null) {
        if (sec.callout!.title.toLowerCase().contains(q) ||
            sec.callout!.body.toLowerCase().contains(q)) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  void _resetFilters() {
    setState(() {
      _searchCtrl.clear();
      _roleFilter = _GuideRoleFilter.all;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 880;
    final filtered = _filteredSections(_searchCtrl.text);

    final activeIdx = _activeSectionId == null
        ? -1
        : scholaUserGuideSections.indexWhere((s) => s.id == _activeSectionId);
    final activeSection =
        activeIdx >= 0 ? scholaUserGuideSections[activeIdx] : null;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isWide ? 28 : 12,
        vertical: isWide ? 24 : 14,
      ),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 1100,
          maxHeight: size.height * 0.9,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(18),
                ),
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: p.primarySoftBg,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: p.primarySoftBorder),
                        ),
                        child: Icon(
                          Icons.menu_book_outlined,
                          size: 19,
                          color: p.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Schola User Guide',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            scholaUserGuideEdition,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          final html = buildScholaUserGuideHtml();
                          downloadTextFile(
                            'schola-user-guide.html',
                            html,
                            mime: 'text/html;charset=utf-8',
                          );
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message:
                                'Downloaded schola-user-guide.html with linked Table of Contents.',
                          );
                        },
                        icon: const Icon(Icons.download_outlined, size: 15),
                        label: const Text('Web Guide (.html)'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          printHtml(buildScholaUserGuideHtml());
                        },
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 15,
                        ),
                        label: const Text('Save / Print PDF'),
                      ),
                      IconButton(
                        tooltip: 'Close User Guide',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close,
                          size: 20,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Body: Left TOC Rail + Right Reader Pane
            Expanded(
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 292,
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            border: Border(
                              right: BorderSide(color: p.border),
                            ),
                          ),
                          child: _buildTocRail(context, filtered),
                        ),
                        Expanded(
                          child: _buildReaderPane(
                            context,
                            activeSection: activeSection,
                            activeIdx: activeIdx,
                            filtered: filtered,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            border: Border(
                              bottom: BorderSide(color: p.border),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String?>(
                                      key: ValueKey((
                                        _activeSectionId,
                                        _roleFilter,
                                        filtered.length,
                                      )),
                                      initialValue:
                                          _activeSectionId != null &&
                                              filtered.any(
                                                (s) => s.id == _activeSectionId,
                                              )
                                          ? _activeSectionId
                                          : null,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Jump to Section',
                                        isDense: true,
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text('Table of Contents'),
                                        ),
                                        ...filtered.map(
                                          (sec) => DropdownMenuItem<String?>(
                                            value: sec.id,
                                            child: Text(
                                              '${sec.number}. ${sec.title}',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged: _selectSection,
                                    ),
                                  ),
                                  if (_activeSectionId != null) ...[
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _selectSection(null),
                                      child: const Text('Contents'),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: _buildSearchField(context)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _buildRoleFilterStrip(context),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _buildReaderPane(
                            context,
                            activeSection: activeSection,
                            activeIdx: activeIdx,
                            filtered: filtered,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Search steps, pages, or codes...',
        prefixIcon: const Icon(Icons.search, size: 17),
        isDense: true,
        suffixIcon: _searchCtrl.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() {});
                },
              ),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _buildRoleFilterStrip(BuildContext context) {
    final p = context.schola;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: _GuideRoleFilter.values.map((filter) {
        final active = _roleFilter == filter;
        return InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _roleFilter = filter),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: active ? p.primarySoftBg : p.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: active ? p.primarySoftBorder : p.border,
              ),
            ),
            child: Text(
              filter.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? p.primary : p.textSecondary,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildTocRail(BuildContext context, List<GuideSection> filtered) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: _buildSearchField(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: _buildRoleFilterStrip(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 12, 6),
          child: Text(
            '${filtered.length} OF ${scholaUserGuideSections.length} CHAPTERS',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: p.textMuted,
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
            children: [
              _railTile(
                context,
                numLabel: 'TOC',
                title: 'Table of Contents',
                selected: _activeSectionId == null,
                onTap: () => _selectSection(null),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                child: Divider(height: 1, color: p.border),
              ),
              for (final sec in filtered)
                _railTile(
                  context,
                  numLabel: sec.number,
                  title: sec.title,
                  selected: _activeSectionId == sec.id,
                  onTap: () => _selectSection(sec.id),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _railTile(
    BuildContext context, {
    required String numLabel,
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final p = context.schola;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: selected ? p.primarySoftBg : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: selected
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.primarySoftBorder),
                  )
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    numLabel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? p.primary : p.textMuted,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? p.primary : p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReaderPane(
    BuildContext context, {
    required GuideSection? activeSection,
    required int activeIdx,
    required List<GuideSection> filtered,
  }) {
    final p = context.schola;
    if (activeSection == null) {
      return SingleChildScrollView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TABLE OF CONTENTS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: p.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Step-by-Step Guide to the Updated Schola Workspace',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Filter by role or search for any task (for example, Load Logs, Quick Jump, Data Templates, or Copy From). Click Save / Print PDF above for an offline copy with working links.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  children: [
                    Icon(Icons.search_off_outlined, size: 28, color: p.textMuted),
                    const SizedBox(height: 8),
                    Text(
                      'No matching guide chapters',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Try a broader keyword or switch the role filter back to All.',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _resetFilters,
                      child: const Text('Reset Filters'),
                    ),
                  ],
                ),
              )
            else
              for (final sec in filtered)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _selectSection(sec.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: p.primarySoftBg,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: p.primarySoftBorder),
                            ),
                            child: Text(
                              sec.number,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      sec.title,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    ScholaBadge(
                                      label: sec.audience,
                                      foreground: p.textSecondary,
                                      background: p.surfaceMuted,
                                      borderColor: p.border,
                                    ),
                                  ],
                                ),
                                if (sec.pathHint != null &&
                                    sec.pathHint!.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    sec.pathHint!,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Text(
                                  sec.summary,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(
                            Icons.arrow_forward,
                            size: 18,
                            color: p.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
      );
    }

    final prev = activeIdx > 0 ? scholaUserGuideSections[activeIdx - 1] : null;
    final next = activeIdx + 1 < scholaUserGuideSections.length
        ? scholaUserGuideSections[activeIdx + 1]
        : null;

    return SingleChildScrollView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SECTION ${activeSection.number}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: p.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    activeSection.title,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
              ScholaBadge(
                label: activeSection.audience,
                foreground: p.primary,
                background: p.primarySoftBg,
                borderColor: p.primarySoftBorder,
              ),
            ],
          ),
          if (activeSection.pathHint != null &&
              activeSection.pathHint!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(Icons.place_outlined, size: 14, color: p.textMuted),
                Text(
                  'Where to find it: ${activeSection.pathHint!}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 12),
          Text(
            activeSection.summary,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: p.textSecondary,
            ),
          ),
          if (activeSection.subsections.length > 1) ...[
            const SizedBox(height: 12),
            Text(
              'IN THIS SECTION',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: activeSection.subsections
                  .map(
                    (sub) => ActionChip(
                      label: Text(
                        sub.title,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      backgroundColor: p.surfaceSubtle,
                      side: BorderSide(color: p.border),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _jumpToSubsection(sub.id),
                    ),
                  )
                  .toList(),
            ),
          ],
          for (final sub in activeSection.subsections)
            Container(
              key: _keyForSubsection(sub.id),
              margin: const EdgeInsets.only(top: 18),
              padding: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    sub.title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sub.summary,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: p.textSecondary,
                    ),
                  ),
                  if (sub.steps.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (var s = 0; s < sub.steps.length; s++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.textPrimary,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '${s + 1}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.surface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                sub.steps[s],
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (sub.bullets.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final b in sub.bullets) _bulletRow(context, b),
                  ],
                ],
              ),
            ),
          if (activeSection.table != null) ...[
            const SizedBox(height: 18),
            _buildTable(context, activeSection.table!),
          ],
          if (activeSection.callout != null) ...[
            const SizedBox(height: 18),
            _buildCallout(context, activeSection.callout!),
          ],
          const SizedBox(height: 24),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              prev != null
                  ? TextButton.icon(
                      onPressed: () => _selectSection(prev.id),
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: Text('${prev.number}. ${prev.title}'),
                    )
                  : const SizedBox.shrink(),
              OutlinedButton.icon(
                onPressed: () => _selectSection(null),
                icon: const Icon(Icons.checklist_outlined, size: 16),
                label: const Text('Table of Contents'),
              ),
              next != null
                  ? FilledButton.tonalIcon(
                      onPressed: () => _selectSection(next.id),
                      icon: const Icon(Icons.arrow_forward, size: 16),
                      label: Text('${next.number}. ${next.title}'),
                    )
                  : const SizedBox.shrink(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bulletRow(BuildContext context, String text) {
    final p = context.schola;
    final colonIdx = text.indexOf(': ');
    final hasLead = colonIdx > 0 && colonIdx < 48;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7, left: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 7, right: 10),
            decoration: BoxDecoration(
              color: p.primary,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: hasLead
                ? RichText(
                    text: TextSpan(
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: p.textSecondary,
                        fontFamily: 'Plus Jakarta Sans',
                      ),
                      children: [
                        TextSpan(
                          text: '${text.substring(0, colonIdx)}: ',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        TextSpan(text: text.substring(colonIdx + 2)),
                      ],
                    ),
                  )
                : Text(
                    text,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: p.textSecondary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(BuildContext context, GuideTableData table) {
    final p = context.schola;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (table.caption != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Text(
                table.caption!.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.textMuted,
                ),
              ),
            ),
          LayoutBuilder(
            builder: (ctx, box) {
              final minW = table.headers.length <= 2 ? 520.0 : 680.0;
              final targetW = box.maxWidth > minW ? box.maxWidth : minW;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: targetW,
                  child: Table(
                    defaultVerticalAlignment: TableCellVerticalAlignment.top,
                    columnWidths: table.headers.length == 2
                        ? const {
                            0: FlexColumnWidth(1.1),
                            1: FlexColumnWidth(2.0),
                          }
                        : {
                            for (var i = 0; i < table.headers.length; i++)
                              i: const FlexColumnWidth(1.0),
                          },
                    border: TableBorder(
                      horizontalInside: BorderSide(color: p.border),
                    ),
                    children: [
                      TableRow(
                        decoration: BoxDecoration(color: p.surfaceSubtle),
                        children: table.headers
                            .map(
                              (h) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  h,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      for (final row in table.rows)
                        TableRow(
                          children: [
                            for (var i = 0; i < row.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  row[i],
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    fontWeight: i == 0
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: i == 0
                                        ? p.textPrimary
                                        : p.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCallout(BuildContext context, GuideCallout callout) {
    final p = context.schola;
    final (bg, border, fg) = switch (callout.tone) {
      GuideCalloutTone.tip => (p.successSoftBg, p.successBorder, p.success),
      GuideCalloutTone.note => (p.warningSoftBg, p.warningBorder, p.warning),
      GuideCalloutTone.info => (p.primarySoftBg, p.primarySoftBorder, p.primary),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            callout.title.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            callout.body,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
