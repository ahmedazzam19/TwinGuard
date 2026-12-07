import 'package:flutter/material.dart';

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
}

Widget _glow(double size, Color color, double alpha) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ),
    ),
  );
}

/// Shared screen background: a soft lavender wash with gentle colour glows.
///
/// Use it as the first child of a Stack:
/// ```dart
/// Stack(children: [
///   const Positioned.fill(child: AppBackdrop()),
///   SafeArea(...),
/// ])
/// ```
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFEEECFE), Color(0xFFF7F6FC)],
              ),
            ),
          ),
          Positioned(
            top: -110,
            right: -90,
            child: _glow(330, _C.primary, 0.24),
          ),
          Positioned(
            top: 420,
            left: -150,
            child: _glow(300, const Color(0xFFEC4899), 0.07),
          ),
          Positioned(
            bottom: -130,
            right: -110,
            child: _glow(320, _C.primary, 0.10),
          ),
        ],
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Floating bottom navigation bar for the five main tabs.
///
/// Drop-in replacement for the default NavigationBar:
/// ```dart
/// bottomNavigationBar: AppNavBar(
///   currentIndex: _index,
///   onTap: (i) => setState(() => _index = i),
/// ),
/// ```
/// Tab order: Attendance, Planner, Insights, Schedule, CGPA, Submit.
class AppNavBar extends StatelessWidget {
  const AppNavBar({super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<_NavItem> _items = [
    _NavItem('Attendance', Icons.fact_check_outlined, Icons.fact_check),
    _NavItem('Planner', Icons.event_available_outlined, Icons.event_available),
    _NavItem('Insights', Icons.auto_graph, Icons.auto_graph),
    _NavItem('Schedule', Icons.calendar_month_outlined, Icons.calendar_month),
    _NavItem('CGPA', Icons.school_outlined, Icons.school),
    _NavItem('Submit', Icons.cloud_upload_outlined, Icons.cloud_upload),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _C.bg,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_C.ink, _C.inkSoft],
              ),
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: _C.ink.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _items.length; i++)
                    _buildItem(i, _items[i]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(int index, _NavItem item) {
    final selected = index == currentIndex;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: EdgeInsets.symmetric(
            horizontal: selected ? 15 : 12,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color: selected ? _C.lime : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? item.activeIcon : item.icon,
                size: 22,
                color: selected ? _C.ink : Colors.white.withValues(alpha: 0.62),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 7),
                        child: Text(
                          item.label,
                          maxLines: 1,
                          style: const TextStyle(
                            color: _C.ink,
                            fontWeight: FontWeight.w900,
                            fontSize: 12.5,
                            letterSpacing: -0.1,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}