import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 可拖动的自定义滚动条：视觉上很细，但右侧有一整条宽触发区，
/// 手指不需要精准按到 6px 的滑块上。
class DragScrollbar extends StatefulWidget {
  const DragScrollbar({
    super.key,
    required this.controller,
    this.width = 24,
    this.thumbWidth = 7,
  });

  final ScrollController controller;

  /// 触发区宽度（这条区域内的竖向拖动都会控制滚动）
  final double width;

  /// 视觉上滑块的宽度
  final double thumbWidth;

  @override
  State<DragScrollbar> createState() => _DragScrollbarState();
}

class _DragScrollbarState extends State<DragScrollbar> {
  double _track = 0;
  bool _dragging = false;

  double _thumbHeight(double track, double maxExtent, double viewport) {
    if (maxExtent <= 0 || track <= 0) return track;
    final ratio = viewport / (maxExtent + viewport);
    return (track * ratio).clamp(44.0, track);
  }

  void _dragTo(double localY) {
    final pos = widget.controller.position;
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0 || _track <= 0) return;
    final thumbH = _thumbHeight(_track, maxExtent, pos.viewportDimension);
    final usable = (_track - thumbH).clamp(1.0, double.infinity);
    final fraction = ((localY - thumbH / 2) / usable).clamp(0.0, 1.0);
    widget.controller.jumpTo(fraction * maxExtent);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (d) {
        _dragging = true;
        HapticFeedback.selectionClick();
        _dragTo(d.localPosition.dy);
        setState(() {});
      },
      onVerticalDragUpdate: (d) => _dragTo(d.localPosition.dy),
      onVerticalDragEnd: (_) {
        _dragging = false;
        setState(() {});
      },
      onVerticalDragCancel: () {
        _dragging = false;
        setState(() {});
      },
      onTapDown: (d) => _dragTo(d.localPosition.dy),
      child: SizedBox(
        width: widget.width,
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            return LayoutBuilder(
              builder: (context, constraints) {
                _track = constraints.maxHeight;
                if (!widget.controller.hasClients) {
                  return const SizedBox.shrink();
                }
                final pos = widget.controller.position;
                final maxExtent = pos.maxScrollExtent;
                final thumbH = _thumbHeight(_track, maxExtent, pos.viewportDimension);
                final usable = (_track - thumbH).clamp(1.0, double.infinity);
                final top = maxExtent <= 0
                    ? 0.0
                    : (pos.pixels / maxExtent).clamp(0.0, 1.0) * usable;

                return Stack(
                  children: [
                    // 视觉滑块
                    Positioned(
                      top: top,
                      right: (widget.width - widget.thumbWidth) / 2,
                      width: widget.thumbWidth,
                      height: thumbH,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.outline.withValues(alpha: _dragging ? 0.85 : 0.45),
                            borderRadius: BorderRadius.circular(widget.thumbWidth / 2),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
