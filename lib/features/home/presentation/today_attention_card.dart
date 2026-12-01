import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/attention_items.dart';

/// Role-specific "what needs me today" card shown at the top of Home.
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

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.today_outlined, color: Color(0xFF2563EB)),
              const SizedBox(width: 10),
              Text(
                switch (role) {
                  PortalRole.parent => 'Your children today',
                  PortalRole.teacher => 'Your day',
                  PortalRole.admin => 'Needs attention',
                },
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (pendingSteps.isNotEmpty) ...[
            Text(
              'Getting started: ${steps.length - pendingSteps.length} of ${steps.length} done',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            for (final s in steps)
              _Row(
                icon: s.done
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: s.done
                    ? const Color(0xFF10B981)
                    : const Color(0xFF94A3B8),
                text: s.label,
                actionLabel: s.done ? null : 'Set up',
                onTap: s.done ? null : () => context.go(s.route),
              ),
            const Divider(height: 20),
          ],
          if (items.isEmpty)
            const _Row(
              icon: Icons.check_circle_outline,
              color: Color(0xFF10B981),
              text: 'You\'re all caught up. Nothing needs attention right now.',
            )
          else
            for (final i in items)
              _Row(
                icon: i.level == AttentionLevel.warning
                    ? Icons.error_outline
                    : Icons.info_outline,
                color: i.level == AttentionLevel.warning
                    ? const Color(0xFFD97706)
                    : const Color(0xFF2563EB),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B)),
            ),
          ),
          if (actionLabel != null && onTap != null)
            TextButton(onPressed: onTap, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}
