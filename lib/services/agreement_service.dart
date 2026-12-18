import '../config/api_endpoints.dart';
import 'api_service.dart';
import 'auth_service.dart';

/// Partner Agreement online signing (merchant API).
///
/// All wording (title, key terms, checkbox text, OTP and thank-you text) comes
/// from the server, so the legal text is never duplicated in the app.
class AgreementService {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();

  Future<void> _ensureAuthenticated() async {
    if (_apiService.authToken != null) return;
    final token = await _authService.getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Authentication required. Please login again.');
    }
    _apiService.setAuthToken(token);
  }

  /// Current agreement version plus this restaurant's acceptance status.
  Future<Map<String, dynamic>> getCurrent(int restaurantId) async {
    await _ensureAuthenticated();
    return _apiService.get(
      ApiEndpoints.agreementCurrent,
      queryParameters: {'restaurant_id': restaurantId.toString()},
      type: ApiType.merchant,
    );
  }

  /// Acceptance status for each of the merchant's restaurants.
  Future<List<Map<String, dynamic>>> getStatus() async {
    await _ensureAuthenticated();
    final res = await _apiService.get(ApiEndpoints.agreementStatus, type: ApiType.merchant);
    return List<Map<String, dynamic>>.from(res['restaurants'] as List? ?? const []);
  }

  /// Emails a one-time code to the merchant's account email.
  Future<Map<String, dynamic>> sendOtp(int restaurantId) async {
    await _ensureAuthenticated();
    return _apiService.post(
      ApiEndpoints.agreementSendOtp,
      body: {'restaurant_id': restaurantId, 'agreed': true},
      type: ApiType.merchant,
    );
  }

  /// Records the acceptance (status "waiting for approval").
  Future<Map<String, dynamic>> accept({
    required int restaurantId,
    required String otp,
    required String version,
    required String documentSha256,
  }) async {
    await _ensureAuthenticated();
    return _apiService.post(
      ApiEndpoints.agreementAccept,
      body: {
        'restaurant_id': restaurantId,
        'agreed': true,
        'otp': otp,
        'version': version,
        'document_sha256': documentSha256,
      },
      type: ApiType.merchant,
    );
  }
}
