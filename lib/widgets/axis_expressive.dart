import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/m3_tokens.dart';

/// Compact M3 Expressive status dot (filled when active, hollow ring when idle).
class AxisStatusDot extends StatelessWidget {
  final bool active;
  final Color color;

  const AxisStatusDot({super.key, required this.active, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? color : Colors.transparent,
        border: active ? null : Border.all(color: color, width: 1.5),
      ),
    );
  }
}

/// Compact M3 Expressive tonal info pill.
class AxisInfoChip extends StatelessWidget {
  final Widget? leading;
  final String label;
  final Color containerColor;
  final Color contentColor;
  final VoidCallback? onTap;

  const AxisInfoChip({
    super.key,
    this.leading,
    required this.label,
    required this.containerColor,
    required this.contentColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 7),
          ],
          Text(
            label,
            style: textTheme.labelLarge?.copyWith(
              color: contentColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    return Material(
      color: containerColor,
      borderRadius: MdShape.fullRadius,
      clipBehavior: Clip.antiAlias,
      child: onTap != null ? InkWell(onTap: onTap, child: child) : child,
    );
  }
}

/// Full-width M3 Expressive Connect Button (`references/components/buttons.md`):
/// - Morphs between `28dp` (`extraLarge`) when idle, `44dp` (`Full`) when
///   connected, and `16dp` (`large`) on press with spring scale bounce.
/// - Shows a morphing M3 loading indicator while [isBusy] (connecting).
/// - Sweeps a subtle tonal highlight across the button while [isConnected].
class AxisConnectButton extends StatefulWidget {
  final bool isConnected;
  final bool isBusy;
  final String label;
  final String sublabel;
  final VoidCallback onPressed;

  const AxisConnectButton({
    super.key,
    required this.isConnected,
    this.isBusy = false,
    required this.label,
    required this.sublabel,
    required this.onPressed,
  });

  @override
  State<AxisConnectButton> createState() => _AxisConnectButtonState();
}

class _AxisConnectButtonState extends State<AxisConnectButton>
    with SingleTickerProviderStateMixin {
  bool _isPressed = false;
  late final AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (widget.isConnected && !widget.isBusy) {
      _shimmerCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AxisConnectButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldShimmer = widget.isConnected && !widget.isBusy;
    if (shouldShimmer && !_shimmerCtrl.isAnimating) {
      _shimmerCtrl.repeat();
    } else if (!shouldShimmer && _shimmerCtrl.isAnimating) {
      _shimmerCtrl.stop();
      _shimmerCtrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final double radius = _isPressed
        ? MdShape.large
        : (widget.isConnected ? 44.0 : MdShape.extraLarge);

    final primaryBg = widget.isConnected ? cs.errorContainer : cs.primary;
    final primaryFg = widget.isConnected ? cs.onErrorContainer : cs.onPrimary;

    return SizedBox(
      height: 84,
      width: double.infinity,
      child: Listener(
        onPointerDown: (_) => setState(() => _isPressed = true),
        onPointerUp: (_) => setState(() => _isPressed = false),
        onPointerCancel: (_) => setState(() => _isPressed = false),
        child: AnimatedScale(
          scale: _isPressed ? 0.975 : 1.0,
          duration: MdMotion.fastSpatialDuration,
          curve: MdMotion.expressiveFastSpatial,
          child: AnimatedContainer(
            duration: MdMotion.defaultSpatialDuration,
            curve: MdMotion.expressiveDefaultSpatial,
            decoration: BoxDecoration(
              color: primaryBg,
              borderRadius: BorderRadius.circular(radius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.isConnected && !widget.isBusy)
                  AnimatedBuilder(
                    animation: _shimmerCtrl,
                    builder: (context, _) {
                      final t = _shimmerCtrl.value * 2.4 - 0.7;
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(t - 0.5, -0.3),
                            end: Alignment(t + 0.5, 0.3),
                            colors: [
                              Colors.transparent,
                              primaryFg.withValues(alpha: 0.09),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: widget.isBusy ? null : widget.onPressed,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: AnimatedSwitcher(
                        duration: MdMotion.defaultEffectsDuration,
                        switchInCurve: MdMotion.expressiveDefaultEffects,
                        switchOutCurve: MdMotion.expressiveDefaultEffects,
                        child: Row(
                          key: ValueKey(
                            '${widget.isConnected}-${widget.isBusy}',
                          ),
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: primaryFg.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(
                                  widget.isConnected ? 24 : MdShape.large,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: widget.isBusy
                                  ? _M3MorphingLoadingIndicator(
                                      color: primaryFg,
                                      size: 24,
                                    )
                                  : Icon(
                                      widget.isConnected
                                          ? Icons.stop_rounded
                                          : Icons.power_settings_new_rounded,
                                      size: 26,
                                      color: primaryFg,
                                    ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.emphasizedTitleLarge
                                        ?.copyWith(
                                          color: primaryFg,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.sublabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: primaryFg.withValues(alpha: 0.82),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              widget.isConnected
                                  ? Icons.shield_rounded
                                  : Icons.arrow_forward_rounded,
                              size: 22,
                              color: primaryFg.withValues(alpha: 0.72),
                            ),
                          ],
                        ),
                      ),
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
}

/// Rotating M3 Expressive morphing loading indicator (cycles smoothly between
/// circle, 4-sided diamond, and 6-sided scalloped flower while rotating).
class _M3MorphingLoadingIndicator extends StatefulWidget {
  final Color color;
  final double size;

  const _M3MorphingLoadingIndicator({required this.color, this.size = 20});

  @override
  State<_M3MorphingLoadingIndicator> createState() =>
      _M3MorphingLoadingIndicatorState();
}

class _M3MorphingLoadingIndicatorState extends State<_M3MorphingLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return Transform.rotate(
            angle: _ctrl.value * 2 * math.pi,
            child: CustomPaint(
              painter: _MorphLoaderPainter(
                t: _ctrl.value,
                color: widget.color,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MorphLoaderPainter extends CustomPainter {
  final double t;
  final Color color;

  _MorphLoaderPainter({required this.t, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.44;
    final wave = 0.5 - 0.5 * math.cos(t * 2 * math.pi * 2);
    final k = 0.16 * wave;
    const lobes = 6;
    const samples = 60;
    final path = Path();
    for (var i = 0; i <= samples; i++) {
      final theta = (i / samples) * 2 * math.pi;
      final r = baseR * (1.0 + k * math.cos(lobes * theta));
      final pt = Offset(
        center.dx + r * math.cos(theta),
        center.dy + r * math.sin(theta),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MorphLoaderPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.color != color;
}

/// M3 Expressive selection badge: circle at rest, morphs to rounded square
/// (`12dp`) when selected.
class AxisSelectionBadge extends StatelessWidget {
  final bool selected;
  final Color color;
  final Widget child;

  const AxisSelectionBadge({
    super.key,
    required this.selected,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: MdMotion.fastSpatialDuration,
      curve: MdMotion.expressiveFastSpatial,
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(selected ? MdShape.medium : 999),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// M3 Expressive Hero Emblem for the Dashboard:
/// morphs from a calm circle at rest into a slowly rotating 9-sided MD3 Cookie
/// (`Cookie9Sided`) when connected, while keeping the center icon upright.
class AxisCoreEmblem extends StatefulWidget {
  final bool isConnected;

  const AxisCoreEmblem({super.key, required this.isConnected});

  @override
  State<AxisCoreEmblem> createState() => _AxisCoreEmblemState();
}

class _AxisCoreEmblemState extends State<AxisCoreEmblem>
    with TickerProviderStateMixin {
  late final AnimationController _morphCtrl;
  late final Animation<double> _morphAnim;
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      duration: MdMotion.defaultSpatialDuration,
      value: widget.isConnected ? 1.0 : 0.0,
    );
    _morphAnim = CurvedAnimation(
      parent: _morphCtrl,
      curve: MdMotion.expressiveDefaultSpatial,
    );
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.isConnected) {
      _spinCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AxisCoreEmblem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isConnected && !oldWidget.isConnected) {
      _morphCtrl.forward();
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else if (!widget.isConnected && oldWidget.isConnected) {
      _morphCtrl.reverse();
      _spinCtrl.stop();
    }
  }

  @override
  void dispose() {
    _morphCtrl.dispose();
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fillColor = widget.isConnected
        ? cs.primaryContainer
        : cs.surfaceContainerHighest;
    final ringColor = widget.isConnected
        ? cs.primary.withValues(alpha: 0.45)
        : cs.outlineVariant;

    return SizedBox(
      width: 112,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([_morphAnim, _spinCtrl]),
            builder: (context, _) {
              final progress = _morphAnim.value;
              final angle = _spinCtrl.value * 2 * math.pi * progress;
              return Transform.rotate(
                angle: angle,
                child: CustomPaint(
                  size: const Size.square(104),
                  painter: _CookieEmblemPainter(
                    progress: progress,
                    fillColor: fillColor,
                    ringColor: ringColor,
                  ),
                ),
              );
            },
          ),
          Icon(
            widget.isConnected
                ? Icons.vpn_lock_rounded
                : Icons.shield_outlined,
            size: 40,
            color: widget.isConnected
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _CookieEmblemPainter extends CustomPainter {
  final double progress;
  final Color fillColor;
  final Color ringColor;

  _CookieEmblemPainter({
    required this.progress,
    required this.fillColor,
    required this.ringColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.width / 2;

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    if (progress < 0.01) {
      final r = baseRadius * 0.88;
      canvas.drawCircle(center, r, fillPaint);
      canvas.drawCircle(center, r, strokePaint);
      return;
    }

    const lobes = 9;
    final k = 0.12 * progress.clamp(0.0, 1.25);
    final rScale = baseRadius * (0.88 - 0.02 * progress.clamp(0.0, 1.0));
    const samples = 108;
    final path = Path();
    for (var i = 0; i <= samples; i++) {
      final theta = (i / samples) * 2 * math.pi;
      final r = rScale * (1.0 + k * math.cos(lobes * theta));
      final pt = Offset(
        center.dx + r * math.cos(theta),
        center.dy + r * math.sin(theta),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _CookieEmblemPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.ringColor != ringColor;
  }
}

/// Decorative 9-sided MD3 Cookie for the Home screen corner, rotating in sync
/// with [AxisCoreEmblem] when connected.
class AxisCornerCookie extends StatefulWidget {
  final bool isConnected;
  final double size;

  const AxisCornerCookie({
    super.key,
    required this.isConnected,
    this.size = 220,
  });

  @override
  State<AxisCornerCookie> createState() => _AxisCornerCookieState();
}

class _AxisCornerCookieState extends State<AxisCornerCookie>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      if (_lastElapsed == Duration.zero) {
        _lastElapsed = elapsed;
        return;
      }
      final dt = (elapsed - _lastElapsed).inMicroseconds / 1e6;
      _lastElapsed = elapsed;
      if (dt <= 0 || dt > 0.5) return;
      // 12s per revolution when connected (synced with AxisCoreEmblem),
      // 72s per revolution when idle for a very slow ambient drift.
      final revPerSec = widget.isConnected ? (1.0 / 12.0) : (1.0 / 72.0);
      _angle.value = (_angle.value + dt * revPerSec * 2 * math.pi) % (2 * math.pi);
    });
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fillColor = widget.isConnected
        ? cs.primary.withValues(alpha: 0.16)
        : cs.onSurfaceVariant.withValues(alpha: 0.08);
    final ringColor = widget.isConnected
        ? cs.primary.withValues(alpha: 0.24)
        : cs.outlineVariant.withValues(alpha: 0.25);

    return IgnorePointer(
      child: ValueListenableBuilder<double>(
        valueListenable: _angle,
        builder: (context, angle, child) {
          return Transform.rotate(
            angle: angle,
            child: child,
          );
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _CookieEmblemPainter(
              progress: 1.0,
              fillColor: fillColor,
              ringColor: ringColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps all tab children mounted (preserving state and avoiding rebuilds)
/// while animating transitions with an M3 Expressive Shared Axis motion.
class AxisSharedAxisTabView extends StatefulWidget {
  final int index;
  final Axis axis;
  final List<Widget> children;

  const AxisSharedAxisTabView({
    super.key,
    required this.index,
    required this.axis,
    required this.children,
  });

  @override
  State<AxisSharedAxisTabView> createState() => _AxisSharedAxisTabViewState();
}

class _AxisSharedAxisTabViewState extends State<AxisSharedAxisTabView>
    with SingleTickerProviderStateMixin {
  static final Animation<Offset> _zeroOffset = AlwaysStoppedAnimation<Offset>(
    Offset.zero,
  );

  late final AnimationController _ctrl;
  late final Animation<double> _outCurve;
  late final Animation<double> _inCurve;
  late final Animation<double> _outOpacity;
  late final Animation<double> _inOpacity;
  late final Tween<Offset> _outSlideTween;
  late final Tween<Offset> _inSlideTween;
  late final Animation<Offset> _outSlide;
  late final Animation<Offset> _inSlide;
  int _previousIndex = 0;
  bool _transitioning = false;

  @override
  void initState() {
    super.initState();
    _previousIndex = widget.index;
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _outCurve = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 0.5, curve: Curves.easeOutCubic),
    );
    _inCurve = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 1.0, curve: Curves.easeOutCubic),
    );
    _outOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(_outCurve);
    _inOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(_inCurve);
    _outSlideTween = Tween<Offset>(begin: Offset.zero, end: Offset.zero);
    _inSlideTween = Tween<Offset>(begin: Offset.zero, end: Offset.zero);
    _outSlide = _outSlideTween.animate(_outCurve);
    _inSlide = _inSlideTween.animate(_inCurve);
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _transitioning = false;
          _previousIndex = widget.index;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant AxisSharedAxisTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _previousIndex = oldWidget.index;
      final direction = widget.index > oldWidget.index ? 1.0 : -1.0;
      _outSlideTween.begin = Offset.zero;
      _outSlideTween.end = _fractionalOffset(-0.018 * direction);
      _inSlideTween.begin = _fractionalOffset(0.025 * direction);
      _inSlideTween.end = Offset.zero;
      _transitioning = true;
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Offset _fractionalOffset(double amount) {
    return widget.axis == Axis.horizontal
        ? Offset(amount, 0.0)
        : Offset(0.0, amount);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          () {
            final isCurrent = i == widget.index;
            final isOutgoing = _transitioning && i == _previousIndex && !isCurrent;
            final isVisible = isCurrent || isOutgoing;

            final opacity = isOutgoing
                ? _outOpacity
                : (isCurrent && _transitioning ? _inOpacity : kAlwaysCompleteAnimation);
            final slide = isOutgoing
                ? _outSlide
                : (isCurrent && _transitioning ? _inSlide : _zeroOffset);

            return Visibility(
              visible: isVisible,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: IgnorePointer(
                ignoring: !isCurrent,
                child: TickerMode(
                  enabled: isVisible,
                  child: FadeTransition(
                    opacity: opacity,
                    child: SlideTransition(
                      position: slide,
                      child: RepaintBoundary(
                        child: widget.children[i],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}
