import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/app_typography.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';

/// Searchable ECO filter dropdown with all 500 individual ECO codes
/// Allows filtering by ECO code or opening name
class EcoFilterDropdown extends StatefulWidget {
  const EcoFilterDropdown({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final GameEcoFilter value;
  final ValueChanged<GameEcoFilter> onChanged;

  @override
  State<EcoFilterDropdown> createState() => _EcoFilterDropdownState();
}

class _EcoFilterDropdownState extends State<EcoFilterDropdown>
    with SingleTickerProviderStateMixin {
  bool _isExpanded = false;
  String _searchQuery = '';
  late AnimationController _animationController;
  late Animation<double> _expandAnimation;
  late Animation<double> _rotationAnimation;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  // Each family uses darker ink on light chips and brighter ink on dark ones.
  static const _categoryColors = {
    'A': (light: Color(0xFF3730A3), dark: Color(0xFFA5B4FC)),
    'B': (light: Color(0xFF78420D), dark: Color(0xFFFBBF24)),
    'C': (light: Color(0xFF065638), dark: Color(0xFF34D399)),
    'D': (light: Color(0xFF551FA3), dark: Color(0xFFC4B5FD)),
    'E': (light: Color(0xFF891146), dark: Color(0xFFF9A8D4)),
  };

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _rotationAnimation = Tween<double>(begin: 0, end: 0.5).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
      if (_isExpanded) {
        _animationController.forward();
        // Focus search field when expanded
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) _searchFocusNode.requestFocus();
        });
      } else {
        _animationController.reverse();
        _searchController.clear();
        _searchQuery = '';
      }
    });
  }

  void _selectItem(GameEcoFilter item) {
    widget.onChanged(item);
    _toggleExpanded();
  }

  Color _getCategoryColor(String? letter) {
    final colors = context.chessColors;
    final category = _categoryColors[letter?.toUpperCase()];
    if (category == null) return colors.foreground;
    return colors.isLight ? category.light : category.dark;
  }

  List<MapEntry<String, String>> _getFilteredOpenings() {
    final query = _searchQuery.toLowerCase().trim();
    final entries = EcoOpenings.codeToName.entries.toList();

    if (query.isEmpty) {
      return entries;
    }

    return entries.where((entry) {
      final code = entry.key.toLowerCase();
      final name = entry.value.toLowerCase();
      return code.contains(query) || name.contains(query);
    }).toList();
  }

  Map<String, List<MapEntry<String, String>>> _groupByCategory(
    List<MapEntry<String, String>> entries,
  ) {
    final grouped = <String, List<MapEntry<String, String>>>{};
    for (final entry in entries) {
      final category = entry.key[0];
      grouped.putIfAbsent(category, () => []).add(entry);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header (collapsed state)
        GestureDetector(
          onTap: _toggleExpanded,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color:
                  _isExpanded
                      ? context.chessColors.foreground
                      : context.chessColors.panel,
              borderRadius:
                  _isExpanded
                      ? BorderRadius.vertical(top: Radius.circular(12.br))
                      : BorderRadius.circular(12.br),
              border: Border.all(
                color:
                    _isExpanded
                        ? context.chessColors.foreground.withValues(alpha: 0.2)
                        : context.chessColors.divider,
              ),
            ),
            child: Row(
              children: [
                // Category badge if specific code selected
                if (!widget.value.isAll) ...[
                  _buildCategoryBadge(
                    widget.value.categoryLetter!,
                    isHeader: true,
                  ),
                  SizedBox(width: 12.w),
                ],
                // Selected value text
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.value.isAll
                            ? 'All Openings'
                            : widget.value.code!,
                        style: AppTypography.textSmMedium.copyWith(
                          color:
                              _isExpanded
                                  ? context.chessColors.background
                                  : context.chessColors.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!widget.value.isAll) ...[
                        SizedBox(height: 2.h),
                        Text(
                          EcoOpenings.getOpeningName(widget.value.code) ?? '',
                          style: AppTypography.textXsRegular.copyWith(
                            color:
                                _isExpanded
                                    ? context.chessColors.background.withValues(
                                      alpha: 0.75,
                                    )
                                    : context.chessColors.hint,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                // Chevron
                RotationTransition(
                  turns: _rotationAnimation,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20.ic,
                    color:
                        _isExpanded
                            ? context.chessColors.background.withValues(
                              alpha: 0.7,
                            )
                            : context.chessColors.hint,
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
            constraints: BoxConstraints(maxHeight: 320.h),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(12.br),
              ),
              border: Border(
                left: BorderSide(color: context.chessColors.divider),
                right: BorderSide(color: context.chessColors.divider),
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Search field
                _buildSearchField(),
                // Options list
                Flexible(child: _buildOptionsList()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    return Container(
      padding: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 8.h),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.chessColors.divider.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          onChanged: (value) => setState(() => _searchQuery = value),
          style: AppTypography.textSmMedium.copyWith(
            color: context.chessColors.foreground,
          ),
          decoration: InputDecoration(
            hintText: 'Search',
            hintStyle: AppTypography.textSmRegular.copyWith(
              color: context.chessColors.hint,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18.ic,
              color: context.chessColors.hint,
            ),
            prefixIconConstraints: BoxConstraints(minWidth: 36.w),
            suffixIcon:
                _searchQuery.isNotEmpty
                    ? GestureDetector(
                      onTap: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      child: Icon(
                        Icons.close_rounded,
                        size: 16.ic,
                        color: context.chessColors.hint,
                      ),
                    )
                    : null,
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 8.h),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionsList() {
    final filtered = _getFilteredOpenings();

    if (filtered.isEmpty) {
      return Padding(
        padding: EdgeInsets.all(20.sp),
        child: Text(
          'No openings found',
          style: AppTypography.textSmRegular.copyWith(
            color: context.chessColors.hint,
          ),
        ),
      );
    }

    final grouped = _groupByCategory(filtered);
    final categories = grouped.keys.toList()..sort();

    return Scrollbar(
      controller: _scrollController,
      thumbVisibility: true,
      radius: Radius.circular(4.br),
      child: ListView(
        controller: _scrollController,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          // "All Openings" option at top
          if (_searchQuery.isEmpty) _buildAllOpeningsOption(),

          // Grouped by category
          for (final category in categories) ...[
            _buildCategoryHeader(category, grouped[category]!.length),
            ...grouped[category]!.map(_buildOpeningItem),
          ],
        ],
      ),
    );
  }

  Widget _buildAllOpeningsOption() {
    final isSelected = widget.value.isAll;

    return GestureDetector(
      onTap: () => _selectItem(GameEcoFilter.all),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? context.chessColors.foreground.withValues(alpha: 0.05)
                  : null,
          border: Border(
            bottom: BorderSide(
              color: context.chessColors.divider.withValues(alpha: 0.5),
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 28.w,
              height: 28.w,
              decoration: BoxDecoration(
                color: context.chessColors.foreground.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6.br),
              ),
              child: Icon(
                Icons.grid_view_rounded,
                size: 16.ic,
                color: context.chessColors.foreground.withValues(alpha: 0.8),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                'All Openings',
                style: AppTypography.textSmMedium.copyWith(
                  color: context.chessColors.foreground,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_rounded,
                size: 18.ic,
                color: context.chessColors.foreground,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryHeader(String category, int count) {
    final color = _getCategoryColor(category);
    final categoryInfo = EcoOpenings.getCategory(category);

    return Container(
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 6.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        border: Border(
          bottom: BorderSide(color: color.withValues(alpha: 0.15)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 22.w,
            height: 22.w,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4.br),
            ),
            child: Center(
              child: Text(
                category,
                style: AppTypography.textSmBold.copyWith(
                  color: color,
                  fontSize: 12.f,
                ),
              ),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              categoryInfo?.name ?? '',
              style: AppTypography.textXsMedium.copyWith(
                color: color,
                letterSpacing: 0.3,
              ),
            ),
          ),
          Text(
            '$count',
            style: AppTypography.textXsRegular.copyWith(color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildOpeningItem(MapEntry<String, String> entry) {
    final code = entry.key;
    final name = entry.value;
    final color = _getCategoryColor(code[0]);
    final isSelected = widget.value.code == code;

    return GestureDetector(
      onTap: () => _selectItem(GameEcoFilter.forCode(code)),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.08) : null,
          border: Border(
            bottom: BorderSide(
              color: context.chessColors.divider.withValues(alpha: 0.3),
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            // ECO Code badge
            Container(
              width: 40.w,
              height: 26.h,
              decoration: BoxDecoration(
                color:
                    isSelected
                        ? color.withValues(alpha: 0.2)
                        : color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4.br),
                border: Border.all(
                  color: color.withValues(alpha: isSelected ? 0.4 : 0.2),
                  width: 0.5,
                ),
              ),
              child: Center(
                child: Text(
                  code,
                  style: AppTypography.textXsBold.copyWith(
                    color: color,
                    fontSize: 11.f,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
            SizedBox(width: 12.w),
            // Opening name
            Expanded(
              child: Text(
                name,
                style: AppTypography.textSmRegular.copyWith(
                  color: context.chessColors.foreground.withValues(
                    alpha: isSelected ? 1.0 : 0.85,
                  ),
                  fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Check mark if selected
            if (isSelected) ...[
              SizedBox(width: 8.w),
              Icon(Icons.check_rounded, size: 16.ic, color: color),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryBadge(String letter, {bool isHeader = false}) {
    final color = _getCategoryColor(letter);
    final isExpanded = isHeader && _isExpanded;

    return Container(
      width: 28.w,
      height: 28.w,
      decoration: BoxDecoration(
        color: isExpanded ? color : color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6.br),
        border: Border.all(
          color: color.withValues(alpha: isExpanded ? 0.3 : 0.4),
          width: 1,
        ),
      ),
      child: Center(
        child: Text(
          letter,
          style: AppTypography.textSmBold.copyWith(
            color: isExpanded ? context.chessColors.background : color,
            fontSize: 13.f,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}
