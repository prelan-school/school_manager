import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../auth/data/firebase_auth_repository.dart';
import '../../data/announcement_repository.dart';
import '../announcements_page.dart';

class PinnedAnnouncementsBanner extends ConsumerStatefulWidget {
  const PinnedAnnouncementsBanner({super.key});

  @override
  ConsumerState<PinnedAnnouncementsBanner> createState() =>
      _PinnedAnnouncementsBannerState();
}

class _PinnedAnnouncementsBannerState
    extends ConsumerState<PinnedAnnouncementsBanner> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(announcementProvider.notifier).loadAnnouncements();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final annState = ref.watch(announcementProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);

    final pinned = annState.items
        .where(
          (item) =>
              item.pinned &&
              announcementVisibleToUser(
                item: item,
                role: role,
                ecs: ecs,
                scope: scope,
                linkedLearnerIds: user?.linkedLearnerIds ?? const [],
              ),
        )
        .toList();

    if (pinned.isEmpty) {
      return const SizedBox.shrink();
    }

    final top = pinned.first;
    final extraCount = pinned.length - 1;
    final needsAck = top.requiresAck && !annState.myAckedIds.contains(top.id);

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: ScholaCard(
        color: p.primarySoftBg,
        borderColor: p.primarySoftBorder,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        onTap: () => PortalNavigator.go(context, '/announcements'),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.campaign_outlined, size: 20, color: p.primary),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          extraCount > 0
                              ? '${top.title} (+$extraCount more pinned)'
                              : top.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          top.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (needsAck)
                  ScholaBadge(
                    label: 'Ack Required',
                    foreground: p.warning,
                    background: p.warningSoftBg,
                    borderColor: p.warningBorder,
                  ),
                TextButton(
                  onPressed: () =>
                      PortalNavigator.go(context, '/announcements'),
                  child: const Text('View Notices'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
