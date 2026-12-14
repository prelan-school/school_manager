import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/attention_items.dart';

/// Role-specific "what needs me today" card shown in Home and attention views.
class TodayAttentionCard extends StatelessWidget {
  const TodayAttentionCard({
    super.key,
    required this.state,
    required this.user,
    required this.role,
  });

  final SchoolEcsState state;
  final AuthUser? user;
  final PortalRole role;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final items = computeAttentionItems(
      state: state,
      role: role,
      today: DateTime.now(),
      teacherId: user?.teacherId,
      linkedLearnerIds: user?.linkedLearnerIds ?? const [],
    );
    final steps = role == PortalRole.admin
        ? computeSetupSteps(state)
        : <SetupStep>[];
    final pendingSteps = steps.where((s) => !s.done).toList();

    return ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: p.primarySoftBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.primarySoftBorder),
                ),
                child: Icon(Icons.today_outlined, size: 16, color: p.primary),
              ),
              const SizedBox(width: 10),
              Text(
                switch (role) {
                  PortalRole.parent => 'Your Children Today',
                  PortalRole.teacher => 'Your Day at a Glance',
                  PortalRole.admin => 'Needs Attention Today',
                },
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (pendingSteps.isNotEmpty) ...[
            Text(
              'Getting started: ${steps.length - pendingSteps.length} of ${steps.length} completed',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            for (final s in steps)
              _Row(
                icon: s.done
                    ? Icons.check_circle_outline
                    : Icons.radio_button_unchecked,
                color: s.done ? p.success : p.textMuted,
                text: s.label,
                actionLabel: s.done ? null : 'Set up',
                onTap: s.done ? null : () => context.go(s.route),
              ),
            Divider(height: 24, color: p.divider),
          ],
          if (items.isEmpty)
            _Row(
              icon: Icons.check_circle_outline,
              color: p.success,
              text: "You're all caught up. Nothing needs attention right now.",
            )
          else
            for (final i in items)
              _Row(
                icon: i.level == AttentionLevel.warning
                    ? Icons.error_outline
                    : Icons.info_outline,
                color: i.level == AttentionLevel.warning ? p.warning : p.primary,
                text: i.message,
                actionLabel: i.actionLabel,
                onTap: () => context.go(i.route),
              ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.color,
    required this.text,
    this.actionLabel,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String text;
  final String? actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
          ),
          if (actionLabel != null && onTap != null)
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                foregroundColor: p.primary,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}
