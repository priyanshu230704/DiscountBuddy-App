import 'package:discount_buddy/core/duo/duo_display_service.dart';
import 'package:flutter/material.dart';
import '../design/app_colors.dart';
import '../design/app_typography.dart';

class AppAppBar extends StatefulWidget implements PreferredSizeWidget {
  const AppAppBar({
    super.key,
    required this.titleText,
    this.centerTitle = false,
    this.actions,
    this.bottom,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.backgroundColor = AppColors.surface,
    this.foregroundColor = AppColors.textPrimary,
  });

  final String titleText;
  final bool centerTitle;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  State<AppAppBar> createState() => _AppAppBarState();
}

class _AppAppBarState extends State<AppAppBar> {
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
  void didUpdateWidget(covariant AppAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publish();
  }

  @override
  void dispose() {
    DuoDisplayService.instance.removeBack(_id);
    super.dispose();
  }

  VoidCallback? _backAction() {
    final leading = widget.leading;
    if (leading is IconButton && leading.onPressed != null) {
      return leading.onPressed;
    }
    if (leading != null || !widget.automaticallyImplyLeading) return null;
    if (!(ModalRoute.of(context)?.canPop ?? false)) return null;
    return () => Navigator.maybeOf(context)?.maybePop();
  }

  IconData _iconData() {
    final leading = widget.leading;
    if (leading is IconButton && leading.icon is Icon) {
      final icon = (leading.icon as Icon).icon;
      if (icon != null) return icon;
    }
    return Icons.arrow_back_ios_new_rounded;
  }

  void _publish() {
    final onPressed = _backAction();
    if (onPressed == null) {
      DuoDisplayService.instance.removeBack(_id);
      return;
    }
    DuoDisplayService.instance.upsertBack(
      id: _id,
      route: ModalRoute.of(context),
      onPressed: onPressed,
      icon: _iconData(),
      iconColor: widget.foregroundColor,
      iconSize: 20,
      backgroundColor: widget.backgroundColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DuoDisplayService.instance,
      builder: (context, _) {
        final inRail = DuoDisplayService.instance.backIsPresented(_id);
        return AppBar(
          title: Text(
            widget.titleText,
            style: AppTypography.title.copyWith(
              fontWeight: FontWeight.w600,
              fontSize: 24,
              color: widget.foregroundColor,
            ),
          ),
          centerTitle: widget.centerTitle,
          actions: widget.actions,
          bottom: widget.bottom,
          leading: inRail ? const SizedBox.shrink() : widget.leading,
          leadingWidth: inRail ? 0 : null,
          automaticallyImplyLeading: inRail
              ? false
              : widget.automaticallyImplyLeading,
          backgroundColor: widget.backgroundColor,
          foregroundColor: widget.foregroundColor,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          iconTheme: IconThemeData(color: widget.foregroundColor),
        );
      },
    );
  }
}
