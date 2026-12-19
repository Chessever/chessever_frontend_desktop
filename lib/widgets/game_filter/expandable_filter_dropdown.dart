import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/app_typography.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// An open filter inverts the header while the options stay on a panel.
class ExpandableFilterDropdown<T> extends StatefulWidget {
  const ExpandableFilterDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
    this.itemIcon,
    this.itemAssetPath,
  });

  final T value;
  final List<T> items;
  final String Function(T) itemLabel;
  final ValueChanged<T> onChanged;
  final IconData Function(T)? itemIcon;

  /// Asset path for image-based icons (e.g., time control icons)
  final String? Function(T)? itemAssetPath;

  @override
  State<ExpandableFilterDropdown<T>> createState() =>
      _ExpandableFilterDropdownState<T>();
}

class _ExpandableFilterDropdownState<T>
    extends State<ExpandableFilterDropdown<T>>
    with SingleTickerProviderStateMixin {
  bool _isExpanded = false;
  late AnimationController _animationController;
  late Animation<double> _expandAnimation;
  late Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    );
    _rotationAnimation = Tween<double>(begin: 0, end: 0.5).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
      if (_isExpanded) {
        _animationController.forward();
      } else {
        _animationController.reverse();
      }
    });
  }

  void _selectItem(T item) {
    widget.onChanged(item);
    _toggleExpanded();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final ink = _isExpanded ? colors.background : colors.foreground;
    final selectedAsset = widget.itemAssetPath?.call(widget.value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header (clickable area)
        GestureDetector(
          onTap: _toggleExpanded,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: _isExpanded ? colors.foreground : colors.panel,
              borderRadius:
                  _isExpanded
                      ? BorderRadius.vertical(top: Radius.circular(12.br))
                      : BorderRadius.circular(12.br),
              border: Border.all(
                color:
                    _isExpanded
                        ? colors.foreground.withValues(alpha: 0.2)
                        : colors.divider,
              ),
            ),
            child: Row(
              children: [
                // Asset image icon (preferred)
                if (widget.itemAssetPath != null) ...[
                  if (selectedAsset != null) ...[
                    Image.asset(
                      selectedAsset,
                      width: 16.sp,
                      height: 16.sp,
                      color:
                          _isExpanded
                              ? ink
                              : colors.tempoAssetTint(selectedAsset),
                      cacheWidth:
                          (16.sp * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                      cacheHeight:
                          (16.sp * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                    ),
                    SizedBox(width: 8.w),
                  ],
                ] else if (widget.itemIcon != null) ...[
                  // Fallback to IconData
                  Icon(widget.itemIcon!(widget.value), size: 18.ic, color: ink),
                  SizedBox(width: 8.w),
                ],
                // Selected value text
                Expanded(
                  child: Text(
                    widget.itemLabel(widget.value),
                    style: AppTypography.textSmMedium.copyWith(color: ink),
                  ),
                ),
                // Chevron with rotation
                RotationTransition(
                  turns: _rotationAnimation,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20.ic,
                    color:
                        _isExpanded ? ink.withValues(alpha: 0.7) : colors.hint,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Expandable options list
        SizeTransition(
          sizeFactor: _expandAnimation,
          axisAlignment: -1,
          child: Container(
            decoration: BoxDecoration(
              color: colors.panel,
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(12.br),
              ),
              border: Border(
                left: BorderSide(color: colors.divider),
                right: BorderSide(color: colors.divider),
                bottom: BorderSide(color: colors.divider),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children:
                  widget.items
                      .where((item) => item != widget.value)
                      .map((item) => _buildOptionItem(item))
                      .toList(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOptionItem(T item) {
    // Check for asset-based icon first
    final assetPath = widget.itemAssetPath?.call(item);
    final hasAssetIcon = assetPath != null;

    // Fallback to IconData
    final hasIcon = widget.itemIcon != null;
    final iconData = hasIcon ? widget.itemIcon!(item) : null;

    return GestureDetector(
      onTap: () => _selectItem(item),
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          children: [
            // Asset image icon (preferred)
            if (hasAssetIcon) ...[
              Image.asset(
                assetPath,
                color: context.chessColors.tempoAssetTint(assetPath),
                width: 16.sp,
                height: 16.sp,
                cacheWidth:
                    (16.sp * MediaQuery.devicePixelRatioOf(context)).round(),
                cacheHeight:
                    (16.sp * MediaQuery.devicePixelRatioOf(context)).round(),
              ),
              SizedBox(width: 8.w),
            ] else if (hasIcon && iconData != null) ...[
              // Fallback to IconData
              Icon(
                iconData,
                size: 18.ic,
                color: context.chessColors.foreground,
              ),
              SizedBox(width: 8.w),
            ],
            Expanded(
              child: Text(
                widget.itemLabel(item),
                style: AppTypography.textSmMedium.copyWith(
                  color: context.chessColors.foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
