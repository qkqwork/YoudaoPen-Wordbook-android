import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 侧边胶囊滚动条。
///
/// 视觉上是一条明显的圆角胶囊（默认 14px 宽），右侧留出 34px 的整条触发区，
/// 点击轨道任意位置可跳转，按住滑动可直接拖动，不需要精准按到滑块上。
class DragScrollbar extends StatefulWidget {
  const DragScrollbar({
    super.key,
    required this.controller,
    this.width = 34,
    this.thumbWidth = 14,
    this.minThumbHeight = 64,
    this.alwaysVisible = true,
  });

  final ScrollController controller;

  /// 触发区宽度（整条都可点击/拖动）
  final double width;

  /// 胶囊视觉宽度
  final double thumbWidth;

  /// 滑块最小高度，保证再长的列表也够手指按
  final double minThumbHeight;

  /// 内容不足一屏时是否仍显示
  final bool alwaysVisible;

  @override
  State<DragScrollbar> createState() => _DragScrollbarState();
}

class _DragScrollbarState extends State<DragScrollbar> {
  double _trackHeight = 0;
  bool _dragging = false;

  double _thumbHeight(double maxExtent, double viewport) {
    if (_trackHeight <= 0) return 0;
    if (maxExtent <= 0) return _trackHeight;
    final ratio = viewport / (maxExtent + viewport);
    return (_trackHeight * ratio).clamp(widget.minThumbHeight, _trackHeight);
  }

  void _scrollToFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final pos = widget.controller.position;
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) return;
    widget.controller.jumpTo(fraction.clamp(0.0, 1.0) * maxExtent);
  }

  void _handleDrag(double localY) {
    if (!widget.controller.hasClients || _trackHeight <= 0) return;
    final pos = widget.controller.position;
    final thumbH = _thumbHeight(pos.maxScrollExtent, pos.viewportDimension);
    final usable = (_trackHeight - thumbH).clamp(1.0, double.infinity);
    _scrollToFraction((localY - thumbH / 2) / usable);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) => _handleDrag(d.localPosition.dy),
      onVerticalDragStart: (d) {
        HapticFeedback.selectionClick();
        setState(() => _dragging = true);
        _handleDrag(d.localPosition.dy);
      },
      onVerticalDragUpdate: (d) => _handleDrag(d.localPosition.dy),
      onVerticalDragEnd: (_) => setState(() => _dragging = false),
      onVerticalDragCancel: () => setState(() => _dragging = false),
      child: SizedBox(
        width: widget.width,
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            if (!widget.controller.hasClients) {
              return const SizedBox.shrink();
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                _trackHeight = constraints.maxHeight;
                final pos = widget.controller.position;
                final maxExtent = pos.maxScrollExtent;
                final viewport = pos.viewportDimension;
                final thumbH = _thumbHeight(maxExtent, viewport);
                final usable = (_trackHeight - thumbH).clamp(1.0, double.infinity);
                final canScroll = maxExtent > 0;

                if (!canScroll && !widget.alwaysVisible) {
                  return const SizedBox.shrink();
                }

                final top = canScroll
                    ? (pos.pixels / maxExtent).clamp(0.0, 1.0) * usable
                    : 0.0;

                final thumbColor = _dragging
                    ? scheme.primary
                    : scheme.onSurfaceVariant.withValues(alpha: 0.55);

                return Stack(
                  alignment: Alignment.centerRight,
                  children: [
                    // 凹槽：让滚动条在视觉上"有位置"
                    Positioned(
                      top: 4,
                      bottom: 4,
                      right: 3,
                      width: widget.thumbWidth,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.onSurface.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(widget.thumbWidth / 2),
                          ),
                        ),
                      ),
                    ),
                    // 胶囊滑块
                    Positioned(
                      top: top,
                      right: 3,
                      width: widget.thumbWidth,
                      height: thumbH,
                      child: IgnorePointer(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          decoration: BoxDecoration(
                            color: thumbColor,
                            borderRadius:
                                BorderRadius.circular(widget.thumbWidth / 2),
                            boxShadow: _dragging
                                ? [
                                    BoxShadow(
                                      color: scheme.primary.withValues(alpha: 0.35),
                                      blurRadius: 6,
                                      spreadRadius: 1,
                                    ),
                                  ]
                                : null,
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
