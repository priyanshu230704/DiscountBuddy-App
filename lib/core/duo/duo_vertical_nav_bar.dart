import 'package:discount_buddy/core/duo/duo_display_service.dart';
import 'package:discount_buddy/design/app_colors.dart';
import 'package:discount_buddy/design/app_spacing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paints the shell tabs and the page back control in the system bar region,
/// outside the content column the adaptive window frame already insets.
class DuoVerticalNavHost extends StatelessWidget {
  const DuoVerticalNavHost({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DuoDisplayService.instance,
      builder: (context, _) {
        final service = DuoDisplayService.instance;
        if (!service.presentsVertically) return const SizedBox.shrink();
        final frame = service.geometry.barFrame;
        if (frame == null) return const SizedBox.shrink();

        final tabs = service.activeShellTabs;
        final back = service.activeBackAction;
        if (tabs == null && back == null) return const SizedBox.shrink();

        final media =
            MediaQuery.maybeOf(context) ??
            MediaQueryData.fromView(View.of(context));
        final keyboardTop = media.size.height - media.viewInsets.bottom;
        final bottom = frame.bottom.clamp(frame.top, keyboardTop);
        final height = bottom - frame.top;
        if (height < 1 || frame.width < 1) return const SizedBox.shrink();

        return Positioned(
          key: const ValueKey<String>('duo-vertical-nav'),
          left: frame.left,
          top: frame.top,
          width: frame.width,
          height: height,
          child: DuoVerticalChrome(tabs: tabs, back: back),
        );
      },
    );
  }
}

class DuoVerticalChrome extends StatelessWidget {
  const DuoVerticalChrome({super.key, required this.tabs, required this.back});

  final DuoShellTabs? tabs;
  final DuoBackAction? back;

  @override
  Widget build(BuildContext context) {
    final labelStyle = GoogleFonts.poppins(
      fontSize: 10,
      height: 1.2,
      decoration: TextDecoration.none,
      color: AppColors.textPrimary,
    );
    return DefaultTextStyle(
      // The rail is painted outside the navigator, so it has no Material
      // ancestor. Without this, labels inherit MaterialApp's fallback style,
      // which draws a yellow double underline under every tab.
      style: labelStyle,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          children: [
            if (back != null) _DuoBackControl(action: back!),
            if (tabs != null)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: back != null ? AppSpacing.sm : 0,
                  ),
                  child: _DuoTabPill(tabs: tabs!),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tall capsule for the shell tabs. A border only — no bar fill — so the
/// rail stays a simple oval beside the phone column.
class _DuoTabPill extends StatelessWidget {
  const _DuoTabPill({required this.tabs});

  final DuoShellTabs tabs;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showLabels = constraints.maxWidth >= 52;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.divider),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Column(
              children: [
                for (var index = 0; index < tabs.tabs.length; index++)
                  Expanded(
                    child: _DuoTabItem(
                      tab: tabs.tabs[index],
                      selected: index == tabs.currentIndex,
                      showLabel: showLabels,
                      onTap: () {
                        if (index != tabs.currentIndex) {
                          HapticFeedback.selectionClick();
                        }
                        tabs.onTabSelected(index);
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DuoTabItem extends StatelessWidget {
  const _DuoTabItem({
    required this.tab,
    required this.selected,
    required this.showLabel,
    required this.onTap,
  });

  final DuoNavTab tab;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textDisabled;
    final Widget icon;
    if (tab.asset != null) {
      icon = SvgPicture.asset(
        tab.asset!,
        width: 22,
        height: 22,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
    } else {
      icon = Icon(
        selected ? (tab.activeIcon ?? tab.icon) : tab.icon,
        size: 22,
        color: color,
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 68,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  if (showLabel) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      tab.label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 10,
                        height: 1.2,
                        decoration: TextDecoration.none,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DuoBackControl extends StatelessWidget {
  const _DuoBackControl({required this.action});

  final DuoBackAction action;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back',
      child: GestureDetector(
        onTap: action.onPressed,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 48,
          width: double.infinity,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.divider),
              ),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  action.icon,
                  color: action.iconColor,
                  size: action.iconSize,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
