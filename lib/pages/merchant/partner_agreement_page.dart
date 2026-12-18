import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:discount_buddy/design/app_design.dart';
import 'package:discount_buddy/components/app_app_bar.dart';
import '../../services/agreement_service.dart';
import '../../services/api_service.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_gradient_button.dart';

/// Online signing of the DiscountBuddy Restaurant Partner Agreement.
///
/// Flow (Dev Brief): agreement screen (key terms, "Read full agreement",
/// unticked checkbox, Continue) -> one-time code sent by email -> code screen
/// -> thank-you. All wording comes from the server unchanged.
class PartnerAgreementPage extends StatefulWidget {
  final int restaurantId;
  final String restaurantName;

  const PartnerAgreementPage({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
  });

  @override
  State<PartnerAgreementPage> createState() => _PartnerAgreementPageState();
}

enum _Step { loading, agreement, otp, done, alreadyAccepted, error }

class _PartnerAgreementPageState extends State<PartnerAgreementPage> {
  final AgreementService _service = AgreementService();
  final TextEditingController _otpController = TextEditingController();

  _Step _step = _Step.loading;
  Map<String, dynamic> _agreement = const {};
  bool _agreed = false;
  bool _busy = false;
  String? _error;
  String? _sentTo;
  String _thanksText = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _step = _Step.loading;
      _error = null;
      _agreed = false;
      _otpController.clear();
    });
    try {
      final data = await _service.getCurrent(widget.restaurantId);
      final restaurant = Map<String, dynamic>.from(data['restaurant'] as Map? ?? const {});
      if (!mounted) return;
      setState(() {
        _agreement = data;
        _step = restaurant['needs_acceptance'] == false ? _Step.alreadyAccepted : _Step.agreement;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _step = _Step.error;
      });
    }
  }

  Map<String, dynamic> get _restaurantStatus =>
      Map<String, dynamic>.from(_agreement['restaurant'] as Map? ?? const {});

  Future<void> _openFullAgreement() async {
    final url = _agreement['read_url'] as String?;
    if (url == null) return;
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Couldn't open the agreement. You can read it at $url")),
      );
    }
  }

  Future<void> _sendCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await _service.sendOtp(widget.restaurantId);
      if (!mounted) return;
      setState(() {
        _sentTo = res['sent_to'] as String?;
        _step = _Step.otp;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    final code = _otpController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Please enter the code from your email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await _service.accept(
        restaurantId: widget.restaurantId,
        otp: code,
        version: _agreement['version'] as String,
        documentSha256: _agreement['document_sha256'] as String,
      );
      if (!mounted) return;
      setState(() {
        _thanksText = (res['detail'] as String?) ?? (_agreement['thanks_text'] as String? ?? '');
        _step = _Step.done;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 409) {
        // The agreement changed while the merchant was reading: show the new one.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        await _load();
        return;
      }
      setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      appBar: AppAppBar(titleText: 'Partner Agreement', backgroundColor: Colors.transparent),
      body: SafeArea(
        child: switch (_step) {
          _Step.loading => const Center(child: CircularProgressIndicator()),
          _Step.error => _buildMessage(
              icon: Icons.error_outline_rounded,
              title: "Couldn't load the agreement",
              body: _error ?? '',
              action: ('Try again', _load),
            ),
          _Step.agreement => _buildAgreement(),
          _Step.otp => _buildOtp(),
          _Step.done => _buildMessage(
              icon: Icons.check_circle_outline_rounded,
              title: 'Agreement accepted',
              body: _thanksText,
              action: ('Done', () => Navigator.pop(context, true)),
            ),
          _Step.alreadyAccepted => _buildMessage(
              icon: Icons.verified_outlined,
              title: _agreement['title'] as String? ?? 'Partner Agreement',
              body: '${widget.restaurantName}: ${_restaurantStatus['status_label'] ?? 'Accepted'}',
              action: ('Read full agreement', _openFullAgreement),
            ),
        },
      ),
    );
  }

  Widget _buildAgreement() {
    final keyTerms = List<Map<String, dynamic>>.from(_agreement['key_terms'] as List? ?? const []);
    final banner = _restaurantStatus['update_banner'] as Map?;
    return SingleChildScrollView(
      padding: AppSpacing.screenPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_agreement['title'] as String? ?? '', style: AppTypography.title.copyWith(fontSize: 20)),
          const SizedBox(height: 4),
          Text(widget.restaurantName, style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary)),
          if (banner != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _infoBox(banner['text'] as String? ?? ''),
          ],
          const SizedBox(height: AppSpacing.xl),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2F8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBFBFBF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Key terms at a glance',
                    style: AppTypography.bodySmall.copyWith(
                        fontWeight: FontWeight.w800, color: const Color(0xFF1F3864))),
                for (final term in keyTerms) ...[
                  const SizedBox(height: 12),
                  Text(term['label'] as String? ?? '',
                      style: AppTypography.bodySmall.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(term['text'] as String? ?? '', style: AppTypography.bodySmall),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextButton.icon(
            onPressed: _openFullAgreement,
            icon: const Icon(Icons.description_outlined),
            label: const Text('Read full agreement'),
          ),
          const SizedBox(height: AppSpacing.md),
          InkWell(
            onTap: () => setState(() => _agreed = !_agreed),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _agreed,
                  onChanged: (v) => setState(() => _agreed = v ?? false),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_agreement['checkbox_text'] as String? ?? '',
                        style: AppTypography.bodySmall),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) _errorText(_error!),
          const SizedBox(height: AppSpacing.xl),
          AppGradientButton(
            onPressed: (!_agreed || _busy) ? null : _sendCode,
            isLoading: _busy,
            child: Text('Continue',
                style: AppTypography.bodySmall
                    .copyWith(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildOtp() {
    return SingleChildScrollView(
      padding: AppSpacing.screenPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_agreement['otp_screen_text'] as String? ?? '',
              style: AppTypography.title.copyWith(fontSize: 18)),
          if (_sentTo != null) ...[
            const SizedBox(height: 6),
            Text('Sent to $_sentTo',
                style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary)),
          ],
          const SizedBox(height: AppSpacing.xl),
          TextField(
            controller: _otpController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Code', counterText: ''),
          ),
          if (_error != null) _errorText(_error!),
          const SizedBox(height: AppSpacing.xl),
          AppGradientButton(
            onPressed: _busy ? null : _confirm,
            isLoading: _busy,
            child: Text('Confirm',
                style: AppTypography.bodySmall
                    .copyWith(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _sendCode,
              child: const Text('Send a new code'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String body,
    required (String, VoidCallback) action,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 72, color: AppColors.merchantIndigo),
            const SizedBox(height: AppSpacing.lg),
            Text(title, style: AppTypography.title.copyWith(fontSize: 20), textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.md),
            Text(body,
                style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
                textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xl),
            AppGradientButton(
              onPressed: action.$2,
              child: Text(action.$1,
                  style: AppTypography.bodySmall
                      .copyWith(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoBox(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.merchantIndigo.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text, style: AppTypography.bodySmall.copyWith(fontWeight: FontWeight.w600)),
      );

  Widget _errorText(String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(text, style: AppTypography.bodySmall.copyWith(color: AppColors.error)),
      );
}
