import 'package:flutter/material.dart';
import 'package:discount_buddy/theme/app_colors.dart';
import 'package:discount_buddy/design/app_typography.dart';
import '../providers/auth_provider.dart';
import 'app_gradient_button.dart';
import 'generic_bottom_sheet.dart';

/// One-time "Want deals by email?" prompt for existing diners.
///
/// The server decides when to show it (`profile.show_marketing_prompt`):
/// customers who have never answered and have not opted in. Both buttons
/// record an answer, so it is never shown again. Closing the sheet without
/// choosing leaves it unanswered and it comes back on a later app start.
class MarketingConsentSheet extends StatefulWidget {
  const MarketingConsentSheet({super.key});

  static bool _shownThisSession = false;

  /// Shows the prompt if the signed-in diner still needs to answer it.
  static Future<void> maybeShow(BuildContext context) async {
    if (_shownThisSession) return;
    final auth = AuthProvider();
    if (!auth.isAuthenticated || auth.isGuestMode || auth.isMerchant) return;
    if (auth.user?.profile?.showMarketingPrompt != true) return;
    _shownThisSession = true;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const MarketingConsentSheet(),
    );
    // Closed without an answer (or saving failed): allow asking again next app start only.
  }

  @override
  State<MarketingConsentSheet> createState() => _MarketingConsentSheetState();
}

class _MarketingConsentSheetState extends State<MarketingConsentSheet> {
  bool _saving = false;

  Future<void> _answer(bool optIn) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await AuthProvider().setMarketingConsent(
      optIn: optIn,
      source: 'in_app_prompt',
    );
    if (!mounted) return;
    if (!ok) {
      // Keep the sheet open so the user can try again.
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't save your choice. Please try again.")),
      );
      return;
    }
    // Only close this sheet if it is still the top route (user may have dragged it away).
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
    if (optIn) {
      messenger.showSnackBar(
        const SnackBar(content: Text("You're in! Look out for our deals email.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GenericBottomSheet(
      title: 'Restaurant deals by email',
      showCloseButton: !_saving,
      onClose: _saving ? null : () => Navigator.pop(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.mark_email_unread_outlined, size: 64, color: AppColors.primary),
              const SizedBox(height: 20),
              Text(
                'Want the best restaurant deals near you by email?',
                style: AppTypography.headline.copyWith(color: AppColors.textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                'About one email a week. You can unsubscribe at any time.',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: AppGradientButton(
                  onPressed: _saving ? null : () => _answer(true),
                  isLoading: _saving,
                  child: Text(
                    'Yes, send me deals',
                    style: AppTypography.bodySmall.copyWith(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _saving ? null : () => _answer(false),
                child: Text(
                  'No thanks',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings switch for marketing emails (Profile > Email preferences).
class MarketingEmailsSettingsSheet extends StatefulWidget {
  const MarketingEmailsSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const MarketingEmailsSettingsSheet(),
    );
  }

  @override
  State<MarketingEmailsSettingsSheet> createState() => _MarketingEmailsSettingsSheetState();
}

class _MarketingEmailsSettingsSheetState extends State<MarketingEmailsSettingsSheet> {
  final AuthProvider _auth = AuthProvider();
  late bool _value = _auth.user?.profile?.hasMarketingConsent ?? false;
  bool _saving = false;

  Future<void> _toggle(bool optIn) async {
    final previous = _value;
    setState(() {
      _value = optIn;
      _saving = true;
    });
    final ok = await _auth.setMarketingConsent(optIn: optIn, source: 'settings_toggle');
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!ok) _value = previous;
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save your choice. Please try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GenericBottomSheet(
      title: 'Email preferences',
      showCloseButton: true,
      onClose: () => Navigator.pop(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                value: _value,
                onChanged: _saving ? null : _toggle,
                activeColor: AppColors.primary,
                title: Text(
                  'Deals and offers by email',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                subtitle: Text(
                  'The best restaurant deals near you, about once a week.',
                  style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Account emails (verification codes, booking updates) are always sent.',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
