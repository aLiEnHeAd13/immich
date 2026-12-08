import 'package:flutter/material.dart';

/// Wraps a memory card with pinch-to-zoom support and the left/right tap
/// areas used to navigate between assets.
///
/// While the content is zoomed (or two fingers are on the screen) the parent
/// is notified via [onLockChanged] so it can disable the surrounding
/// [PageView]s. A tap while zoomed resets the zoom instead of navigating.
class MemoryZoomable extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final VoidCallback onTapPrevious;
  final VoidCallback onTapNext;
  final ValueChanged<bool> onLockChanged;

  const MemoryZoomable({
    super.key,
    required this.child,
    required this.onTapPrevious,
    required this.onTapNext,
    required this.onLockChanged,
    this.enabled = true,
  });

  @override
  State<MemoryZoomable> createState() => _MemoryZoomableState();
}

class _MemoryZoomableState extends State<MemoryZoomable> with SingleTickerProviderStateMixin {
  static const double _maxScale = 5.0;

  late final TransformationController _controller;
  late final AnimationController _resetController;
  Animation<Matrix4>? _resetAnimation;

  int _pointers = 0;
  bool _zoomed = false;
  bool _lastLock = false;

  @override
  void initState() {
    super.initState();
    _controller = TransformationController()..addListener(_onTransformChanged);
    _resetController = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))
      ..addListener(() {
        final animation = _resetAnimation;
        if (animation != null) {
          _controller.value = animation.value;
        }
      });
  }

  @override
  void dispose() {
    // Never leave the parent in a locked state when we go away.
    if (_lastLock) {
      final callback = widget.onLockChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) => callback(false));
    }
    _resetController.dispose();
    _controller
      ..removeListener(_onTransformChanged)
      ..dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) {
      setState(() => _zoomed = zoomed);
    }
    _updateLock();
  }

  void _updateLock() {
    final lock = _zoomed || _pointers >= 2;
    if (lock != _lastLock) {
      _lastLock = lock;
      widget.onLockChanged(lock);
    }
  }

  void _resetZoom() {
    _resetController.stop();
    _resetAnimation = Matrix4Tween(
      begin: _controller.value,
      end: Matrix4.identity(),
    ).animate(CurvedAnimation(parent: _resetController, curve: Curves.easeOut));
    _resetController.forward(from: 0);
  }

  void _onTap(VoidCallback navigate) {
    if (_zoomed) {
      _resetZoom();
    } else {
      navigate();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return _buildContent(widget.child);
    }

    return Listener(
      onPointerDown: (_) {
        _pointers++;
        _updateLock();
      },
      onPointerUp: (_) {
        _pointers = (_pointers - 1).clamp(0, 10);
        _updateLock();
      },
      onPointerCancel: (_) {
        _pointers = (_pointers - 1).clamp(0, 10);
        _updateLock();
      },
      child: _buildContent(
        InteractiveViewer(
          transformationController: _controller,
          minScale: 1.0,
          maxScale: _maxScale,
          clipBehavior: Clip.hardEdge,
          child: widget.child,
        ),
      ),
    );
  }

  Widget _buildContent(Widget content) {
    return Stack(
      children: [
        Positioned.fill(child: content),
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _onTap(widget.onTapPrevious),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _onTap(widget.onTapNext),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
