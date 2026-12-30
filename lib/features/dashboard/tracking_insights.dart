import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/refund_item.dart';
import '../../services/refund_insights.dart';

/// Dashboard section that answers "what is coming, when, and who is late?".
/// Driven entirely by stored refund data (see [RefundInsights]).
class TrackingInsights extends StatelessWidget {
  const TrackingInsights({
    super.key,
    required this.insights,
    required this.onOpen,
    required this.onShowOverdue,
  });

  final RefundInsights insights;
  final void Function(RefundItem item) onOpen;
  final VoidCallback onShowOverdue;

  @override
  Widget build(BuildContext context) {
    final next = insights.nextArrival;
    final overdue = insights.overdue;
    final slow = insights.merchantStats
        .where((m) => m.avgDaysToComplete != null)
        .toList()
      ..sort((a, b) => b.avgDaysToComplete!.compareTo(a.avgDaysToComplete!));

    if (next == null && overdue.isEmpty && slow.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        children: [
          if (overdue.isNotEmpty)
            _Entrance(
              delay: 0,
              child: _OverdueBanner(
                count: overdue.length,
                totals: insights.overdueByCurrency,
                onTap: onShowOverdue,
              ),
            ),
          if (next != null) ...[
            if (overdue.isNotEmpty) const SizedBox(height: 12),
            _Entrance(
              delay: 90,
              child: _NextArrivalCard(
                item: next,
                now: insights.now,
                moreCount: math.max(0, insights.arrivingWithin(7).length - 1),
                onTap: () => onOpen(next),
              ),
            ),
          ],
          if (slow.isNotEmpty) ...[
            const SizedBox(height: 12),
            _Entrance(delay: 180, child: _PayerChips(stats: slow.take(6).toList())),
          ],
        ],
      ),
    );
  }
}

String formatMoney(Map<String, double> byCurrency) => byCurrency.entries
    .map((e) => '${e.key}${e.value.toStringAsFixed(e.value % 1 == 0 ? 0 : 2)}')
    .join(' + ');

String dueLabel(DateTime due, DateTime now) {
  final d = DateTime(due.year, due.month, due.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (d <= 0) return 'due today';
  if (d == 1) return 'due tomorrow';
  return 'due in $d days';
}

// ── next arrival ─────────────────────────────────────────────────────────────
class _NextArrivalCard extends StatelessWidget {
  const _NextArrivalCard({
    required this.item,
    required this.now,
    required this.moreCount,
    required this.onTap,
  });

  final RefundItem item;
  final DateTime now;
  final int moreCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = RefundInsights.progress(item, now);
    final due = item.expectedByDate!;
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              ProgressRing(progress: p, size: 64, color: _ringColor(p)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('NEXT TO ARRIVE',
                        style: theme.textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.1, color: AppColors.textMuted)),
                    const SizedBox(height: 4),
                    Text(item.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '${item.formattedAmount} · ${dueLabel(due, now)}'
                      '${moreCount > 0 ? ' · +$moreCount more this week' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  static Color _ringColor(double p) =>
      Color.lerp(AppColors.primary, AppColors.pending, p.clamp(0.0, 1.0))!;
}

// ── overdue ──────────────────────────────────────────────────────────────────
class _OverdueBanner extends StatefulWidget {
  const _OverdueBanner({required this.count, required this.totals, required this.onTap});

  final int count;
  final Map<String, double> totals;
  final VoidCallback onTap;

  @override
  State<_OverdueBanner> createState() => _OverdueBannerState();
}

class _OverdueBannerState extends State<_OverdueBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    // Respect reduced-motion: only pulse when animations are allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !MediaQuery.of(context).disableAnimations) {
        _pulse.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFDC2626);
    final noun = widget.count == 1 ? 'refund is' : 'refunds are';
    return Material(
      color: red.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              ScaleTransition(
                scale: Tween(begin: 1.0, end: 1.18)
                    .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
                child: const Icon(Icons.notification_important_rounded, color: red),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${widget.count} $noun late · ${formatMoney(widget.totals)} '
                  'past the promised date. Tap to follow up.',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: red, fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(Icons.chevron_right, color: red),
            ],
          ),
        ),
      ),
    );
  }
}

// ── payer reliability ────────────────────────────────────────────────────────
class _PayerChips extends StatelessWidget {
  const _PayerChips({required this.stats});

  final List<MerchantStat> stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('HOW LONG THEY TAKE',
            style: theme.textTheme.labelSmall
                ?.copyWith(letterSpacing: 1.1, color: AppColors.textMuted)),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: stats.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final s = stats[i];
              final d = s.avgDaysToComplete!;
              final label = d < 1 ? '<1 day' : '${d.toStringAsFixed(d < 10 ? 1 : 0)} days';
              return Chip(
                visualDensity: VisualDensity.compact,
                label: Text('${s.merchant} · $label'),
                backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                side: BorderSide.none,
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── reusable animated pieces ─────────────────────────────────────────────────

/// Fade + rise on first build, staggered by [delay] ms.
class _Entrance extends StatelessWidget {
  const _Entrance({required this.child, required this.delay});

  final Widget child;
  final int delay;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + delay),
      curve: Interval(delay / (420 + delay), 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 14), child: c),
      ),
      child: child,
    );
  }
}

/// Circular progress that animates from its previous value whenever it changes.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.progress,
    this.size = 56,
    this.color = AppColors.primary,
    this.center,
  });

  final double progress;
  final double size;
  final Color color;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: still ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, color, AppColors.textMuted.withValues(alpha: 0.15)),
          child: Center(
            child: center ??
                Text('${(v * 100).round()}%',
                    style: Theme.of(context)
                        .textTheme
                        .labelMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track);

  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, base..color = track);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * value, false, base..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.value != value || o.color != color || o.track != track;
}
