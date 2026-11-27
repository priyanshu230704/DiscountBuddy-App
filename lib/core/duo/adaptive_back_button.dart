import 'package:discount_buddy/core/duo/duo_display_service.dart';
import 'package:discount_buddy/design/app_colors.dart';
import 'package:flutter/material.dart';

/// Keeps [child] in its current slot on Android and regular iPhones.
///
/// On iPhone Duo the control is removed from that slot and the same
/// [onPressed] callback is shown at the top of the vertical bar region.
class AdaptiveBackButton extends StatefulWidget {
  const AdaptiveBackButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon = Icons.arrow_back_ios_new_rounded,
    this.iconColor = AppColors.textPrimary,
    this.iconSize = 20,
    this.backgroundColor = AppColors.surface,
    this.verticalPlaceholder = const SizedBox.shrink(),
  });

  final VoidCallback onPressed;
  final Widget child;
  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final Color backgroundColor;

  /// Occupies the original slot while the control lives in the vertical bar.
  final Widget verticalPlaceholder;

  @override
  State<AdaptiveBackButton> createState() => _AdaptiveBackButtonState();
}

class _AdaptiveBackButtonState extends State<AdaptiveBackButton> {
  late final int _id;

  @override
  void initState() {
    super.initState();
    _id = DuoDisplayService.instance.allocateChromeId();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _publish();
  }

  @override
  void didUpdateWidget(covariant AdaptiveBackButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publish();
  }

  @override
  void dispose() {
    DuoDisplayService.instance.removeBack(_id);
    super.dispose();
  }

  void _publish() {
    DuoDisplayService.instance.upsertBack(
      id: _id,
      route: ModalRoute.of(context),
      onPressed: widget.onPressed,
      icon: widget.icon,
      iconColor: widget.iconColor,
      iconSize: widget.iconSize,
      backgroundColor: widget.backgroundColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DuoDisplayService.instance,
      builder: (context, _) {
        if (DuoDisplayService.instance.backIsPresented(_id)) {
          return widget.verticalPlaceholder;
        }
        return widget.child;
      },
    );
  }
}
