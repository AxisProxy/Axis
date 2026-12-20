import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../backup_service.dart';
import '../core_service.dart';
import '../localization.dart';
import '../platform/axis_platform.dart';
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
                      final t = _shimmerCtrl.value * 3.2 - 1.6;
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
                                  if (widget.sublabel.trim().isNotEmpty) ...[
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
  final double size;

  const AxisCoreEmblem({
    super.key,
    required this.isConnected,
    this.size = 112,
  });

  @override
  State<AxisCoreEmblem> createState() => _AxisCoreEmblemState();
}

class _AxisCoreEmblemState extends State<AxisCoreEmblem>
    with TickerProviderStateMixin {
  late final AnimationController _morphCtrl;
  late final Animation<double> _morphAnim;
  late final Ticker _spinTicker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  Duration _lastElapsed = Duration.zero;
  double _currentRevPerSec = 0.0;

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
    _currentRevPerSec = widget.isConnected ? (1.0 / 12.0) : 0.0;
    _spinTicker = createTicker(_onSpinTick);
    if (widget.isConnected) {
      _spinTicker.start();
    }
  }

  void _onSpinTick(Duration elapsed) {
    if (_lastElapsed == Duration.zero) {
      _lastElapsed = elapsed;
      return;
    }
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.5) return;

    final targetRevPerSec = widget.isConnected ? (1.0 / 12.0) : 0.0;
    final lerpFactor = 1.0 - math.exp(-dt * 3.0);
    _currentRevPerSec += (targetRevPerSec - _currentRevPerSec) * lerpFactor;

    if (!widget.isConnected && _currentRevPerSec < 0.0002) {
      _currentRevPerSec = 0.0;
      _spinTicker.stop();
      _lastElapsed = Duration.zero;
      return;
    }
    _angle.value =
        (_angle.value + dt * _currentRevPerSec * 2 * math.pi) % (2 * math.pi);
  }

  @override
  void didUpdateWidget(covariant AxisCoreEmblem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isConnected && !oldWidget.isConnected) {
      _morphCtrl.forward();
      if (!_spinTicker.isActive) {
        _lastElapsed = Duration.zero;
        _spinTicker.start();
      }
    } else if (!widget.isConnected && oldWidget.isConnected) {
      _morphCtrl.reverse();
    }
  }

  @override
  void dispose() {
    _morphCtrl.dispose();
    _spinTicker.dispose();
    _angle.dispose();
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

    final scale = widget.size / 112.0;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RepaintBoundary(
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([_morphAnim, _angle]),
              builder: (context, _) {
                final progress = _morphAnim.value;
                return Transform.rotate(
                  angle: _angle.value,
                  child: CustomPaint(
                    size: Size.square(104 * scale),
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
              size: 40 * scale,
              color: widget.isConnected
                  ? cs.onPrimaryContainer
                  : cs.onSurfaceVariant,
            ),
          ],
        ),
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
  double _currentRevPerSec = 1.0 / 72.0;

  @override
  void initState() {
    super.initState();
    _currentRevPerSec = widget.isConnected ? (1.0 / 12.0) : 0.0;
    _ticker = createTicker((elapsed) {
      if (_lastElapsed == Duration.zero) {
        _lastElapsed = elapsed;
        return;
      }
      final dt = (elapsed - _lastElapsed).inMicroseconds / 1e6;
      _lastElapsed = elapsed;
      if (dt <= 0 || dt > 0.5) return;
      // 12s per revolution when connected (synced with AxisCoreEmblem);
      // smoothly ramps down to stop when idle to avoid constant mobile GPU repaints.
      final targetRevPerSec = widget.isConnected ? (1.0 / 12.0) : 0.0;
      final lerpFactor = 1.0 - math.exp(-dt * 3.0);
      _currentRevPerSec += (targetRevPerSec - _currentRevPerSec) * lerpFactor;
      if (!widget.isConnected && _currentRevPerSec < 0.0002) {
        _currentRevPerSec = 0.0;
        _ticker.stop();
        _lastElapsed = Duration.zero;
        return;
      }
      _angle.value =
          (_angle.value + dt * _currentRevPerSec * 2 * math.pi) % (2 * math.pi);
    });
    if (widget.isConnected) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant AxisCornerCookie oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isConnected && !oldWidget.isConnected && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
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
      child: RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _angle,
          builder: (context, angle, child) {
            return Transform.rotate(
              angle: angle,
              child: child,
            );
          },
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

/// Data model for a single segment in [AxisConnectedButtonRow].
class AxisConnectedButtonItem {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? tooltip;
  final bool showLabel;
  final bool selected;
  final VoidCallback? onPressed;

  const AxisConnectedButtonItem({
    this.icon,
    this.leading,
    required this.label,
    this.tooltip,
    this.showLabel = true,
    this.selected = false,
    this.onPressed,
  });
}

/// M3 Expressive Connected Button Group: outer ends have pill radius (`20dp`),
/// inner joints have `6dp`, and active toggle segments morph to full pill (`20dp`).
class AxisConnectedButtonRow extends StatelessWidget {
  final List<AxisConnectedButtonItem> items;

  const AxisConnectedButtonRow({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            () {
              final item = items[i];
              final isFirst = i == 0;
              final isLast = i == items.length - 1;
              const outer = Radius.circular(20);
              final inner = item.selected
                  ? const Radius.circular(20)
                  : const Radius.circular(6);
              final radius = BorderRadius.horizontal(
                left: (isFirst || item.selected) ? outer : inner,
                right: (isLast || item.selected) ? outer : inner,
              );
              final bg = item.selected
                  ? cs.primaryContainer
                  : cs.surfaceContainerHigh;
              final fg = item.selected
                  ? cs.onPrimaryContainer
                  : cs.onSurfaceVariant;

              final hasLabel = item.showLabel && item.label.trim().isNotEmpty;
              final button = AnimatedContainer(
                duration: MdMotion.defaultEffectsDuration,
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: radius,
                ),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: item.onPressed,
                    borderRadius: radius,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: hasLabel ? 14 : 18,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (item.leading != null) ...[
                            item.leading!,
                            if (hasLabel) const SizedBox(width: 8),
                          ] else if (item.icon != null) ...[
                            Icon(item.icon, size: 18, color: fg),
                            if (hasLabel) const SizedBox(width: 8),
                          ],
                          if (hasLabel)
                            Text(
                              item.label,
                              style: textTheme.labelLarge?.copyWith(
                                color: fg,
                                fontWeight: item.selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              final tip = item.tooltip ?? item.label;
              return (!hasLabel && tip.isNotEmpty)
                  ? Tooltip(message: tip, child: button)
                  : button;
            }(),
          ],
        ],
      ),
    );
  }
}

/// M3 Expressive collapsible group card with lazy child building and
/// animated chevron rotation.
class AxisProxyGroupCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final int count;
  final bool forceExpanded;
  final List<Widget> Function(BuildContext context) childrenBuilder;

  const AxisProxyGroupCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.count,
    this.forceExpanded = false,
    required this.childrenBuilder,
  });

  @override
  State<AxisProxyGroupCard> createState() => _AxisProxyGroupCardState();
}

class _AxisProxyGroupCardState extends State<AxisProxyGroupCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isOpen = _expanded || widget.forceExpanded;

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: MdSpacing.xs),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: MdShape.largeIncreasedRadius,
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.7),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !isOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MdSpacing.md,
                vertical: MdSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: textTheme.emphasizedTitleMedium),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MdSpacing.xs + 2,
                      vertical: MdSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: cs.secondaryContainer,
                      borderRadius: MdShape.fullRadius,
                    ),
                    child: Text(
                      '${widget.count}',
                      style: textTheme.labelMedium?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: MdSpacing.xs),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0.0,
                    duration: MdMotion.short4,
                    curve: MdMotion.emphasizedDecelerate,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: isOpen
                ? RepaintBoundary(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        MdSpacing.xs,
                        0,
                        MdSpacing.xs,
                        MdSpacing.xs,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: widget.childrenBuilder(context),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// M3 Expressive segmented server row: `20dp` outer caps, `4dp` inner corners,
/// morphing to a `20dp` `primaryContainer` pill when selected, with color-coded ping pill.
class AxisSegmentedServerTile extends StatelessWidget {
  final int index;
  final int totalCount;
  final bool selected;
  final Widget leading;
  final String title;
  final String? subtitle;
  final String? badge;
  final int? pingMs;
  final String timedOutLabel;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  const AxisSegmentedServerTile({
    super.key,
    required this.index,
    required this.totalCount,
    required this.selected,
    required this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    this.pingMs,
    this.timedOutLabel = 'Timeout',
    required this.isFavorite,
    required this.onToggleFavorite,
    this.onTap,
    this.onSecondaryTapDown,
  });

  BorderRadius _segmentedRadius() {
    if (selected || totalCount <= 1) {
      return BorderRadius.circular(20);
    }
    const outer = Radius.circular(20);
    const inner = Radius.circular(4);
    final isFirst = index == 0;
    final isLast = index == totalCount - 1;
    return BorderRadius.vertical(
      top: isFirst ? outer : inner,
      bottom: isLast ? outer : inner,
    );
  }

  Color _pingColor(ColorScheme cs, int ms) {
    if (ms <= 0) return cs.error;
    if (ms < 120) return const Color(0xFF4CAF50);
    if (ms < 260) return const Color(0xFFFFB300);
    return cs.error;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = _segmentedRadius();
    final bg = selected ? cs.primaryContainer : cs.surfaceContainerHigh;
    final titleColor = selected ? cs.onPrimaryContainer : cs.onSurface;
    final subColor = selected
        ? cs.onPrimaryContainer.withValues(alpha: 0.78)
        : cs.onSurfaceVariant;

    return Padding(
      padding: EdgeInsets.only(bottom: index < totalCount - 1 ? 2 : 0),
      child: GestureDetector(
        onSecondaryTapDown: onSecondaryTapDown,
        child: AnimatedContainer(
          duration: MdMotion.defaultSpatialDuration,
          curve: MdMotion.expressiveDefaultSpatial,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MdSpacing.sm,
                  vertical: MdSpacing.xs + 2,
                ),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: MdSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: (selected
                                          ? textTheme.emphasizedTitleSmall
                                          : textTheme.titleSmall)
                                      ?.copyWith(color: titleColor),
                                ),
                              ),
                              if (badge != null && badge!.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? cs.primary.withValues(alpha: 0.14)
                                        : cs.surfaceContainerHighest,
                                    borderRadius: MdShape.fullRadius,
                                  ),
                                  child: Text(
                                    badge!,
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(color: subColor),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (pingMs != null) ...[
                      const SizedBox(width: MdSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _pingColor(cs, pingMs!).withValues(alpha: 0.14),
                          borderRadius: MdShape.fullRadius,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _pingColor(cs, pingMs!),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              pingMs == 0 ? timedOutLabel : '$pingMs ms',
                              style: textTheme.labelSmall?.copyWith(
                                color: _pingColor(cs, pingMs!),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                        color: isFavorite
                            ? cs.tertiary
                            : (selected
                                  ? cs.onPrimaryContainer
                                  : cs.onSurfaceVariant),
                        size: 20,
                      ),
                      onPressed: onToggleFavorite,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Destination descriptor shared by [AxisFloatingNavRail] and [AxisFloatingNavBar].
class AxisNavDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool showStatusDot;

  const AxisNavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.showStatusDot = false,
  });
}

class _NavIconWithStatus extends StatelessWidget {
  final IconData icon;
  final Color color;
  final bool selected;
  final bool showStatusDot;
  final bool isConnected;
  final bool isConnecting;

  const _NavIconWithStatus({
    required this.icon,
    required this.color,
    required this.selected,
    required this.showStatusDot,
    required this.isConnected,
    required this.isConnecting,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dotColor = isConnecting
        ? const Color(0xFFFFB300)
        : (isConnected ? const Color(0xFF4CAF50) : cs.outline);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedScale(
          scale: selected ? 1.08 : 1.0,
          duration: MdMotion.fastSpatialDuration,
          curve: MdMotion.expressiveDefaultSpatial,
          child: Icon(icon, size: 22, color: color),
        ),
        if (showStatusDot && (isConnected || isConnecting))
          Positioned(
            top: -2,
            right: -4,
            child: AnimatedContainer(
              duration: MdMotion.defaultEffectsDuration,
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: cs.surfaceContainerLow,
                  width: 1.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Floating M3 Expressive Navigation Rail with `24dp` outer island corners,
/// brand badge header, live status dot, and spring-sliding active pill.
class AxisFloatingNavRail extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AxisNavDestination> destinations;
  final bool isConnected;
  final bool isConnecting;

  const AxisFloatingNavRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.isConnected = false,
    this.isConnecting = false,
  });

  static const double _railWidth = 84.0;
  static const double _itemHeight = 58.0;
  static const double _itemGap = 6.0;
  static const double _innerPad = 10.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: _railWidth,
      height: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            color: cs.surfaceContainerLow.withValues(alpha: 0.78),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availH = constraints.maxHeight;
                final showLogo = availH >= 355;
                final itemHeight = availH < 290 ? 48.0 : _itemHeight;
                final itemGap = availH < 290 ? 4.0 : _itemGap;
                final verticalPad = availH < 330 ? 8.0 : 14.0;
                final pillTop = selectedIndex * (itemHeight + itemGap);
                final totalListHeight =
                    destinations.length * itemHeight +
                    (destinations.length - 1) * itemGap;

                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: _innerPad,
                    vertical: verticalPad,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showLogo) ...[
                        AnimatedContainer(
                          duration: MdMotion.defaultEffectsDuration,
                          curve: MdMotion.expressiveDefaultEffects,
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: isConnected
                                ? cs.primaryContainer
                                : cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.shield_rounded,
                            size: 24,
                            color: isConnected
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      SizedBox(
                        height: totalListHeight,
                        child: Stack(
                          children: [
                            AnimatedPositioned(
                              duration: MdMotion.fastSpatialDuration,
                              curve: MdMotion.expressiveDefaultSpatial,
                              top: pillTop,
                              left: 0,
                              right: 0,
                              height: itemHeight,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: cs.secondaryContainer,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                            ),
                            Column(
                              children: [
                                for (var i = 0; i < destinations.length; i++) ...[
                                  if (i > 0) SizedBox(height: itemGap),
                                  () {
                                    final dest = destinations[i];
                                    final selected = i == selectedIndex;
                                    final fg = selected
                                        ? cs.onSecondaryContainer
                                        : cs.onSurfaceVariant;
                                    return SizedBox(
                                      height: itemHeight,
                                      width: double.infinity,
                                      child: Material(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(16),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () => onDestinationSelected(i),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              _NavIconWithStatus(
                                                icon: selected
                                                    ? dest.selectedIcon
                                                    : dest.icon,
                                                color: fg,
                                                selected: selected,
                                                showStatusDot:
                                                    dest.showStatusDot,
                                                isConnected: isConnected,
                                                isConnecting: isConnecting,
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                dest.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: textTheme.labelSmall
                                                    ?.copyWith(
                                                  color: fg,
                                                  fontWeight: selected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }(),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating M3 Expressive bottom navigation capsule for compact windows,
/// sharing the same spring-sliding indicator and live status dot.
class AxisFloatingNavBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AxisNavDestination> destinations;
  final bool isConnected;
  final bool isConnecting;

  const AxisFloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.isConnected = false,
    this.isConnecting = false,
  });

  @override
  State<AxisFloatingNavBar> createState() => _AxisFloatingNavBarState();
}

class _AxisFloatingNavBarState extends State<AxisFloatingNavBar> {
  bool _isDragging = false;
  double? _dragLeft;
  int? _hoveredIndex;

  void _beginDrag(double localX, double slotWidth) {
    final maxLeft = (widget.destinations.length - 1) * slotWidth;
    final activeLeft = widget.selectedIndex * slotWidth;
    // If the user grabs inside the current pill, keep its position so it never jumps;
    // otherwise glide it smoothly to the finger.
    final insideActivePill =
        localX >= activeLeft && localX <= activeLeft + slotWidth;
    final initialLeft = insideActivePill
        ? activeLeft
        : (localX - slotWidth / 2).clamp(0.0, maxLeft);
    final hovered = ((initialLeft + slotWidth / 2) / slotWidth)
        .floor()
        .clamp(0, widget.destinations.length - 1);
    HapticFeedback.selectionClick();
    setState(() {
      _isDragging = true;
      _dragLeft = initialLeft;
      _hoveredIndex = hovered;
    });
  }

  void _updateDragByDelta(double dx, double slotWidth) {
    if (!_isDragging) return;
    final maxLeft = (widget.destinations.length - 1) * slotWidth;
    final nextLeft = ((_dragLeft ?? widget.selectedIndex * slotWidth) + dx)
        .clamp(0.0, maxLeft);
    _applyDragLeft(nextLeft, slotWidth);
  }

  void _updateDragToX(double localX, double slotWidth) {
    if (!_isDragging) return;
    final maxLeft = (widget.destinations.length - 1) * slotWidth;
    final nextLeft = (localX - slotWidth / 2).clamp(0.0, maxLeft);
    _applyDragLeft(nextLeft, slotWidth);
  }

  void _applyDragLeft(double nextLeft, double slotWidth) {
    final nextHovered = ((nextLeft + slotWidth / 2) / slotWidth)
        .floor()
        .clamp(0, widget.destinations.length - 1);
    if (nextHovered != _hoveredIndex) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _dragLeft = nextLeft;
      _hoveredIndex = nextHovered;
    });
  }

  void _endDrag({bool cancelled = false}) {
    if (!_isDragging) return;
    final target = cancelled ? null : _hoveredIndex;
    setState(() {
      _isDragging = false;
      _dragLeft = null;
      _hoveredIndex = null;
    });
    if (target != null && target != widget.selectedIndex) {
      HapticFeedback.lightImpact();
      widget.onDestinationSelected(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final effectiveIndex =
        _isDragging ? (_hoveredIndex ?? widget.selectedIndex) : widget.selectedIndex;

    return SafeArea(
      top: false,
      child: Container(
        height: 64,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.42),
                  width: 1,
                ),
              ),
              padding: const EdgeInsets.all(6),
              child: LayoutBuilder(
              builder: (context, constraints) {
                final slotWidth =
                    constraints.maxWidth / widget.destinations.length;
                final pillLeft =
                    _isDragging && _dragLeft != null
                        ? _dragLeft!
                        : widget.selectedIndex * slotWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (details) =>
                      _beginDrag(details.localPosition.dx, slotWidth),
                  onHorizontalDragUpdate: (details) =>
                      _updateDragByDelta(details.delta.dx, slotWidth),
                  onHorizontalDragEnd: (_) => _endDrag(),
                  onHorizontalDragCancel: () => _endDrag(cancelled: true),
                  onLongPressStart: (details) =>
                      _beginDrag(details.localPosition.dx, slotWidth),
                  onLongPressMoveUpdate: (details) =>
                      _updateDragToX(details.localPosition.dx, slotWidth),
                  onLongPressEnd: (_) => _endDrag(),
                  onLongPressCancel: () => _endDrag(cancelled: true),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedPositioned(
                        duration: _isDragging
                            ? Duration.zero
                            : MdMotion.fastSpatialDuration,
                        curve: MdMotion.expressiveDefaultSpatial,
                        left: pillLeft,
                        top: 0,
                        bottom: 0,
                        width: slotWidth,
                        child: AnimatedScale(
                          scale: _isDragging ? 1.07 : 1.0,
                          duration: MdMotion.fastSpatialDuration,
                          curve: MdMotion.expressiveFastSpatial,
                          child: AnimatedContainer(
                            duration: MdMotion.fastEffectsDuration,
                            decoration: BoxDecoration(
                              color: _isDragging
                                  ? cs.secondaryContainer.withValues(alpha: 0.85)
                                  : cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: Colors.white.withValues(
                                  alpha: _isDragging ? 0.28 : 0.0,
                                ),
                                width: 1.2,
                              ),
                              boxShadow: _isDragging
                                  ? [
                                      BoxShadow(
                                        color: cs.primary.withValues(alpha: 0.16),
                                        blurRadius: 14,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : const [],
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < widget.destinations.length; i++)
                            Expanded(
                              child: () {
                                final dest = widget.destinations[i];
                                final selected = i == effectiveIndex;
                                final fg = selected
                                    ? cs.onSecondaryContainer
                                    : cs.onSurfaceVariant;
                                return Material(
                                  color: Colors.transparent,
                                  borderRadius: BorderRadius.circular(22),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => widget.onDestinationSelected(i),
                                    borderRadius: BorderRadius.circular(22),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        _NavIconWithStatus(
                                          icon: selected
                                              ? dest.selectedIcon
                                              : dest.icon,
                                          color: fg,
                                          selected: selected,
                                          showStatusDot: dest.showStatusDot,
                                          isConnected: widget.isConnected,
                                          isConnecting: widget.isConnecting,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          dest.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.labelSmall?.copyWith(
                                            color: fg,
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }(),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// M3 Expressive wavy linear progress indicator with flowing sine wave on the
/// active segment and rounded inactive track.
class AxisWavyLinearProgressIndicator extends StatefulWidget {
  final double value;
  final double height;

  const AxisWavyLinearProgressIndicator({
    super.key,
    required this.value,
    this.height = 12,
  });

  @override
  State<AxisWavyLinearProgressIndicator> createState() =>
      _AxisWavyLinearProgressIndicatorState();
}

class _AxisWavyLinearProgressIndicatorState
    extends State<AxisWavyLinearProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.value.clamp(0.0, 1.0)),
      duration: MdMotion.defaultSpatialDuration,
      curve: MdMotion.emphasizedDecelerate,
      builder: (context, animatedValue, _) {
        return AnimatedBuilder(
          animation: _waveCtrl,
          builder: (context, _) {
            return SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _WavyProgressPainter(
                  value: animatedValue,
                  phase: _waveCtrl.value * 2 * math.pi,
                  activeColor: cs.primary,
                  trackColor: cs.secondaryContainer,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  final double value;
  final double phase;
  final Color activeColor;
  final Color trackColor;

  _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    const strokeWidth = 4.0;
    const gap = 6.0;
    final activeEndX = (size.width * value).clamp(0.0, size.width);

    final trackStartX = activeEndX > 0 ? activeEndX + gap : 0.0;
    if (trackStartX < size.width - strokeWidth) {
      final trackPaint = Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(trackStartX, centerY),
        Offset(size.width - strokeWidth / 2, centerY),
        trackPaint,
      );
    }

    if (activeEndX <= 1.0) return;

    const wavelength = 24.0;
    final amplitude = (size.height - strokeWidth) * 0.36;
    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    const step = 2.0;
    for (var x = 0.0; x <= activeEndX; x += step) {
      final y =
          centerY + math.sin((x / wavelength) * 2 * math.pi - phase) * amplitude;
      if (x == 0.0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final endY =
        centerY +
        math.sin((activeEndX / wavelength) * 2 * math.pi - phase) * amplitude;
    path.lineTo(activeEndX, endY);
    canvas.drawPath(path, activePaint);
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.phase != phase ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// M3 Expressive 3-step First-Run Wizard with corner cookies, morphing hero
/// emblem, live theme/accent preview, wavy progress bar, and subscription import.
class AxisFirstRunWizard extends StatefulWidget {
  final String initialLanguage;
  final String initialThemeMode;
  final Color initialSeedColor;
  final bool initialUseSystemAccent;
  final bool hasSystemAccent;
  final ValueChanged<String> onLanguageChanged;
  final ValueChanged<String> onThemeModeChanged;
  final void Function(Color seedColor, bool useSystemAccent) onAccentChanged;
  final Future<SubscriptionUpdateResult> Function(String url, String? name)
      onImportSubscription;
  final Future<void> Function(SubscriptionUpdateResult? imported) onFinish;
  final Future<void> Function()? onBackupRestored;

  const AxisFirstRunWizard({
    super.key,
    required this.initialLanguage,
    required this.initialThemeMode,
    required this.initialSeedColor,
    required this.initialUseSystemAccent,
    required this.hasSystemAccent,
    required this.onLanguageChanged,
    required this.onThemeModeChanged,
    required this.onAccentChanged,
    required this.onImportSubscription,
    required this.onFinish,
    this.onBackupRestored,
  });

  @override
  State<AxisFirstRunWizard> createState() => _AxisFirstRunWizardState();
}

class _AxisFirstRunWizardState extends State<AxisFirstRunWizard> {
  static const List<Color> _accentSwatches = [
    Color(0xFF00897B), // Teal
    Color(0xFF1E88E5), // Blue
    Color(0xFF5E35B1), // Deep Purple
    Color(0xFFD81B60), // Pink
    Color(0xFFFB8C00), // Amber
  ];

  int _step = 0;
  int _prevStep = 0;
  late String _language;
  late String _themeMode;
  late Color _seedColor;
  late bool _useSystemAccent;
  bool _isBusy = false;
  String? _errorText;
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _language = widget.initialLanguage;
    _themeMode = widget.initialThemeMode;
    _seedColor = widget.initialSeedColor;
    _useSystemAccent = widget.initialUseSystemAccent;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _goToStep(int target) {
    if (_isBusy || target == _step) return;
    setState(() {
      _prevStep = _step;
      _step = target.clamp(0, 2);
      _errorText = null;
    });
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      _urlController.text = text;
      _errorText = null;
    });
  }

  Future<void> _scanQrIntoUrl() async {
    final scanned = await AxisPlatform.instance.scanQrCode();
    if (scanned == null || scanned.isEmpty || !mounted) return;
    setState(() {
      _urlController.text = scanned;
      _errorText = null;
    });
  }

  Future<void> _handleRestoreBackup(AxisStrings s) async {
    if (_isBusy || widget.onBackupRestored == null) return;
    final raw = await AxisPlatform.instance.pickBackupFile();
    if (raw == null || !mounted) return;
    final preview = BackupService.parseBackup(raw);
    if (preview == null) {
      setState(() => _errorText = s.backupInvalid);
      return;
    }
    setState(() {
      _isBusy = true;
      _errorText = null;
    });
    await BackupService.applyBackup(
      preview,
      supportsProxyModes: AxisPlatform.instance.supportsProxyModes,
    );
    if (!mounted) return;
    await widget.onBackupRestored!();
  }

  Future<void> _handleImportAndFinish(AxisStrings s) async {
    if (_isBusy) return;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _isBusy = true);
      await widget.onFinish(null);
      return;
    }
    setState(() {
      _isBusy = true;
      _errorText = null;
    });
    final name = _nameController.text.trim();
    final result = await widget.onImportSubscription(
      url,
      name.isEmpty ? null : name,
    );
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _isBusy = false;
        _errorText = s.subscriptionAddFailed;
      });
      return;
    }
    await widget.onFinish(result);
  }

  IconData _stepIcon(int step) => switch (step) {
    0 => Icons.translate_rounded,
    1 => Icons.palette_rounded,
    _ => Icons.playlist_add_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final s = AxisStrings.of(_language);
    final forward = _step >= _prevStep;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    final stepHeader = Row(
      children: [
        AnimatedRotation(
          turns: _step * 0.11,
          duration: MdMotion.defaultSpatialDuration,
          curve: MdMotion.expressiveDefaultSpatial,
          child: SizedBox(
            width: isCompact ? 56 : 68,
            height: isCompact ? 56 : 68,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size.square(isCompact ? 56 : 68),
                  painter: _CookieEmblemPainter(
                    progress: 1.0,
                    fillColor: cs.primaryContainer,
                    ringColor: cs.primary.withValues(alpha: 0.35),
                  ),
                ),
                AnimatedRotation(
                  turns: -_step * 0.11,
                  duration: MdMotion.defaultSpatialDuration,
                  curve: MdMotion.expressiveDefaultSpatial,
                  child: AnimatedSwitcher(
                    duration: MdMotion.fastSpatialDuration,
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: anim,
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Icon(
                      _stepIcon(_step),
                      key: ValueKey(_step),
                      size: isCompact ? 24 : 28,
                      color: cs.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: MdSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: MdShape.fullRadius,
                ),
                child: Text(
                  '${_step + 1} / 3',
                  style: textTheme.labelMedium?.copyWith(
                    color: cs.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              AxisWavyLinearProgressIndicator(
                value: _isBusy ? 0.92 : (_step + 1) / 3.0,
                height: 12,
              ),
            ],
          ),
        ),
      ],
    );

    final stepBody = AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) {
          final isIncoming = child.key == ValueKey(_step);
          final dir = forward ? 1.0 : -1.0;
          final begin = isIncoming
              ? Offset(0.04 * dir, 0.0)
              : Offset(-0.04 * dir, 0.0);
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: begin,
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(
          key: ValueKey(_step),
          child: _buildStepBody(cs, textTheme, s, isCompact: isCompact),
        ),
      ),
    );

    final actionBar = SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (_step > 0)
            TextButton.icon(
              onPressed: _isBusy ? null : () => _goToStep(_step - 1),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(s.back),
            )
          else if (widget.onBackupRestored != null)
            TextButton.icon(
              onPressed: _isBusy ? null : () => _handleRestoreBackup(s),
              icon: const Icon(Icons.download_rounded),
              label: Text(s.wizardImportBackup),
            )
          else
            const SizedBox.shrink(),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_step < 2)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: MdShape.fullRadius,
                    ),
                  ),
                  onPressed: _isBusy ? null : () => _goToStep(_step + 1),
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(
                    s.continueBtn,
                    style: textTheme.emphasizedLabelLarge?.copyWith(
                      color: cs.onPrimary,
                    ),
                  ),
                )
              else ...[
                TextButton(
                  onPressed: _isBusy
                      ? null
                      : () async {
                          setState(() => _isBusy = true);
                          await widget.onFinish(null);
                        },
                  child: Text(s.wizardSkip),
                ),
                const SizedBox(width: MdSpacing.xs),
                Flexible(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 14 : 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: MdShape.fullRadius,
                      ),
                    ),
                    onPressed: (_isBusy || _urlController.text.trim().isEmpty)
                        ? null
                        : () => _handleImportAndFinish(s),
                    icon: _isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(
                      s.wizardImportAndFinish,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.emphasizedLabelLarge?.copyWith(
                        color: (_isBusy || _urlController.text.trim().isEmpty)
                            ? null
                            : cs.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: cs.surface,
      body: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          const Positioned(
            top: -95,
            left: -95,
            child: AxisCornerCookie(isConnected: false, size: 320),
          ),
          const Positioned(
            bottom: -115,
            right: -115,
            child: AxisCornerCookie(isConnected: false, size: 340),
          ),
          SafeArea(
            child: isCompact
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 40)
                                .clamp(0.0, double.infinity),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  stepHeader,
                                  const SizedBox(height: MdSpacing.lg),
                                  stepBody,
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: MdSpacing.lg),
                                child: actionBar,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(MdSpacing.lg),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Card(
                          elevation: 0,
                          color: cs.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(32),
                            side: BorderSide(
                              color: cs.outlineVariant.withValues(alpha: 0.55),
                              width: 1,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(MdSpacing.lg),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                stepHeader,
                                const SizedBox(height: MdSpacing.lg),
                                stepBody,
                                const SizedBox(height: MdSpacing.lg),
                                actionBar,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepBody(
    ColorScheme cs,
    TextTheme textTheme,
    AxisStrings s, {
    bool isCompact = false,
  }) {
    final titleStyle = (isCompact
            ? textTheme.headlineSmall
            : textTheme.headlineMedium)
        ?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface);
    switch (_step) {
      case 0:
        final langs = <(String, String, String)>[
          ('en', s.english, 'EN'),
          ('ru', s.russian, 'RU'),
          ('zh', s.chinese, '中文'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.welcomeTitle,
              style: titleStyle,
            ),
            const SizedBox(height: 6),
            Text(
              s.welcomeSubtitle,
              style: textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: MdSpacing.md),
            for (var i = 0; i < langs.length; i++) ...[
              if (i > 0) const SizedBox(height: 3),
              () {
                final (code, label, tag) = langs[i];
                final selected = _language == code;
                const outer = Radius.circular(20);
                const inner = Radius.circular(6);
                final radius = selected
                    ? BorderRadius.circular(20)
                    : BorderRadius.vertical(
                        top: i == 0 ? outer : inner,
                        bottom: i == langs.length - 1 ? outer : inner,
                      );
                return AnimatedContainer(
                  duration: MdMotion.fastSpatialDuration,
                  curve: MdMotion.expressiveDefaultSpatial,
                  decoration: BoxDecoration(
                    color: selected
                        ? cs.primaryContainer
                        : cs.surfaceContainerHigh,
                    borderRadius: radius,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        setState(() => _language = code);
                        widget.onLanguageChanged(code);
                      },
                      borderRadius: radius,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MdSpacing.md,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: selected
                                    ? cs.primary
                                    : cs.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                tag,
                                style: textTheme.labelMedium?.copyWith(
                                  color: selected
                                      ? cs.onPrimary
                                      : cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: MdSpacing.sm),
                            Expanded(
                              child: Text(
                                label,
                                style: (selected
                                        ? textTheme.emphasizedTitleMedium
                                        : textTheme.titleMedium)
                                    ?.copyWith(
                                      color: selected
                                          ? cs.onPrimaryContainer
                                          : cs.onSurface,
                                    ),
                              ),
                            ),
                            AnimatedScale(
                              scale: selected ? 1.0 : 0.0,
                              duration: MdMotion.fastSpatialDuration,
                              curve: MdMotion.expressiveDefaultSpatial,
                              child: Icon(
                                Icons.check_circle_rounded,
                                color: cs.primary,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }(),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: MdSpacing.sm),
              Text(
                _errorText!,
                style: textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ],
          ],
        );
      case 1:
        final themes = <(String, String, IconData)>[
          ('system', s.themeSystem, Icons.brightness_auto_rounded),
          ('light', s.themeLight, Icons.light_mode_rounded),
          ('dark', s.themeDark, Icons.dark_mode_rounded),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.appearance,
              style: titleStyle,
            ),
            const SizedBox(height: 6),
            Text(
              s.interfaceSettingsDesc,
              style: textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: MdSpacing.md),
            Row(
              children: [
                for (var i = 0; i < themes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: () {
                      final (mode, label, icon) = themes[i];
                      final selected = _themeMode == mode;
                      const outer = Radius.circular(20);
                      const inner = Radius.circular(6);
                      final radius = selected
                          ? BorderRadius.circular(20)
                          : BorderRadius.horizontal(
                              left: i == 0 ? outer : inner,
                              right: i == themes.length - 1 ? outer : inner,
                            );
                      return AnimatedContainer(
                        duration: MdMotion.fastSpatialDuration,
                        curve: MdMotion.expressiveDefaultSpatial,
                        decoration: BoxDecoration(
                          color: selected
                              ? cs.primaryContainer
                              : cs.surfaceContainerHigh,
                          borderRadius: radius,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              setState(() => _themeMode = mode);
                              widget.onThemeModeChanged(mode);
                            },
                            borderRadius: radius,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 8,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    icon,
                                    size: 22,
                                    color: selected
                                        ? cs.primary
                                        : cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelMedium?.copyWith(
                                      color: selected
                                          ? cs.onPrimaryContainer
                                          : cs.onSurfaceVariant,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }(),
                  ),
                ],
              ],
            ),
            const SizedBox(height: MdSpacing.md),
            Material(
              color: cs.surfaceContainer,
              borderRadius: MdShape.largeIncreasedRadius,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(MdSpacing.md),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.wizardAccentTitle,
                    style: textTheme.labelLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: MdSpacing.sm),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _accentSwatches.map((color) {
                      final selected =
                          !_useSystemAccent &&
                          _seedColor.toARGB32() == color.toARGB32();
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _seedColor = color;
                            _useSystemAccent = false;
                          });
                          widget.onAccentChanged(color, false);
                        },
                        child: AnimatedContainer(
                          duration: MdMotion.fastSpatialDuration,
                          curve: MdMotion.expressiveDefaultSpatial,
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(
                              selected ? 14 : 21,
                            ),
                            border: selected
                                ? Border.all(color: cs.onSurface, width: 2.5)
                                : null,
                          ),
                          child: selected
                              ? const Icon(
                                  Icons.check_rounded,
                                  color: Colors.white,
                                  size: 20,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  if (widget.hasSystemAccent) ...[
                    const SizedBox(height: MdSpacing.xs),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.useWallpaperAccent),
                      value: _useSystemAccent,
                      onChanged: (v) {
                        setState(() => _useSystemAccent = v);
                        widget.onAccentChanged(_seedColor, v);
                      },
                    ),
                  ],
                ],
              ),
            ),
            ),
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.wizardSubTitle,
              style: titleStyle,
            ),
            const SizedBox(height: 6),
            Text(
              s.wizardSubSubtitle,
              style: textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: MdSpacing.md),
            Material(
              color: cs.surfaceContainer,
              borderRadius: MdShape.largeIncreasedRadius,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(MdSpacing.md),
                child: Column(
                children: [
                  TextField(
                    controller: _urlController,
                    enabled: !_isBusy,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText: s.subUrl,
                      prefixIcon: const Icon(Icons.link_rounded),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (AxisPlatform.instance.supportsQrScanner)
                            IconButton(
                              tooltip: s.qrCode,
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                              onPressed: _isBusy ? null : _scanQrIntoUrl,
                            ),
                          IconButton(
                            tooltip: s.wizardPaste,
                            icon: const Icon(Icons.content_paste_rounded),
                            onPressed: _isBusy ? null : _pasteFromClipboard,
                          ),
                        ],
                      ),
                      filled: true,
                      fillColor: cs.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: MdShape.mediumRadius,
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: MdSpacing.sm),
                  TextField(
                    controller: _nameController,
                    enabled: !_isBusy,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: s.subscriptionName,
                      prefixIcon: const Icon(Icons.label_outline_rounded),
                      filled: true,
                      fillColor: cs.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: MdShape.mediumRadius,
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: MdSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MdSpacing.sm,
                  vertical: MdSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: MdShape.mediumRadius,
                ),
                child: Text(
                  _errorText!,
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
          ],
        );
    }
  }
}
