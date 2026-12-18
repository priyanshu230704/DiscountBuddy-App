import 'dart:async';
import 'package:get/get.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../core/analytics/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/firebase_messaging_service.dart';
import '../models/api_user.dart';
import '../models/image_variants.dart';

/// Authentication provider for managing auth state (Singleton)
class AuthProvider extends ChangeNotifier {
  static final AuthProvider _instance = AuthProvider._internal();
  factory AuthProvider() => _instance;
  AuthProvider._internal() {
    _authService.onSessionExpired = _handleSessionExpired;
    _initializeAuth();
  }

  /// The refresh token was rejected and AuthService already wiped storage:
  /// reset push registration state and flip the UI to logged-out.
  Future<void> _handleSessionExpired() async {
    try {
      await FirebaseMessagingService().onSessionEnded();
    } catch (e) {
      debugPrint('DEBUG AuthProvider._handleSessionExpired: $e');
    }
    _user.value = null;
    _isAuthenticated.value = false;
    _isGuestMode.value = false;
    _userRole.value = 'customer';
    notifyListeners();
    AnalyticsService.instance.setUserId(null);
    AnalyticsService.instance.setUserType(null);
  }

  final AuthService _authService = AuthService();

  final Rxn<ApiUser> _user = Rxn<ApiUser>();
  final RxBool _isLoading = false.obs;
  final RxBool _isAuthenticated = false.obs;
  final RxnString _errorMessage = RxnString();
  final RxString _userRole = 'customer'.obs; // 'customer' or 'merchant'
  final RxBool _isGuestMode = false.obs;

  ApiUser? get user => _user.value;
  bool get isLoading => _isLoading.value;
  bool get isAuthenticated => _isAuthenticated.value;
  String? get errorMessage => _errorMessage.value;
  String get userRole => _userRole.value;
  bool get isGuestMode => _isGuestMode.value;
  bool get isAdmin =>
      _userRole.value == 'admin' ||
      (_user.value != null &&
          (_user.value!.isAdmin ||
              _user.value!.isSuperuser ||
              _user.value!.profile?.role == 'admin'));
  bool get isMerchant => _userRole.value == 'merchant';
  bool get isCustomer =>
      _userRole.value == 'customer' || _userRole.value == 'mystery_guest';
  bool get isMysteryGuest => _userRole.value == 'mystery_guest';

  /// Initialize authentication state
  Future<void> _initializeAuth() async {
    _isLoading.value = true;
    notifyListeners();

    try {
      await _authService.initializeAuth();
      final isLoggedIn = await _authService.isLoggedIn();

      // Fast path: tokens + cached user -> restore the session immediately and
      // validate it in the background. Startup must not depend on the network:
      // after the access token expires (30 min) loading the user needs /me ->
      // refresh -> /me, which on a slow server/network outlasted the splash
      // wait and sent logged-in users to the login screen.
      final cachedUser = isLoggedIn ? await _authService.getStoredUser() : null;
      if (cachedUser != null) {
        _user.value = cachedUser;
        final roleVal = cachedUser.profile?.role ?? (cachedUser.isAdmin || cachedUser.isSuperuser ? 'admin' : (cachedUser.isMerchant ? 'merchant' : 'customer'));
        _userRole.value = (cachedUser.isAdmin || cachedUser.isSuperuser || roleVal == 'admin') ? 'admin' : roleVal;
        _isAuthenticated.value = true;
        debugPrint(
          'DEBUG AuthProvider._initializeAuth: restored cached session user=${cachedUser.email}, _userRole=${_userRole.value}',
        );
        // Refreshes the token if needed; only logs out if the refresh token
        // is rejected by the server.
        unawaited(refreshUser());
      } else if (isLoggedIn) {
        ApiUser? user;
        try {
          user = await _authService.getCurrentUser();
        } catch (e) {
          final errorStr = e.toString().toLowerCase();
          if (errorStr.contains('401') || errorStr.contains('unauthorized')) {
            debugPrint('DEBUG AuthProvider._initializeAuth: explicitly unauthorized.');
          } else {
            debugPrint('DEBUG AuthProvider._initializeAuth: Network or other error getting user: $e');
          }
        }
        
        // If getting user fails via network, try getting from secure storage first
        if (user == null) {
          debugPrint('DEBUG AuthProvider._initializeAuth: Current user via network failed, trying local storage...');
          user = await _authService.getStoredUser();
          
          // If no local user, or we want to double check, try refreshing token
          if (user == null) {
            debugPrint('DEBUG AuthProvider._initializeAuth: No local user, trying refresh token...');
            try {
              final success = await _authService.refreshAccessToken();
              if (success) {
                user = await _authService.getCurrentUser();
              }
            } catch (e) {
              debugPrint('DEBUG AuthProvider._initializeAuth: Error refreshing token: $e');
            }
          }
        }

        if (user != null) {
          _user.value = user;
          final roleVal = user.profile?.role ?? (user.isAdmin || user.isSuperuser ? 'admin' : (user.isMerchant ? 'merchant' : 'customer'));
          _userRole.value = (user.isAdmin || user.isSuperuser || roleVal == 'admin') ? 'admin' : roleVal;
          _isAuthenticated.value = true;
          debugPrint(
            'DEBUG AuthProvider._initializeAuth: Logged in as user=${user.email}, _userRole=${_userRole.value}, isAdmin=$isAdmin',
          );
        } else {
          // Only wipe the session if it is really gone (refresh token rejected ->
          // AuthService already cleared storage). On a transient failure (offline,
          // 5xx) keep the stored tokens so the next launch can recover.
          if (await _authService.isLoggedIn()) {
            debugPrint(
              'DEBUG AuthProvider._initializeAuth: could not load user (transient), keeping stored session',
            );
          } else {
            await _authService.logout();
          }
          _isAuthenticated.value = false;
          _userRole.value = 'customer';
        }
      } else {
        _isAuthenticated.value = false;
        _userRole.value = 'customer';
        debugPrint('DEBUG AuthProvider._initializeAuth: not logged in');
      }
    } catch (e) {
      _errorMessage.value = 'Failed to initialize authentication';
      _isAuthenticated.value = false;
      debugPrint('DEBUG AuthProvider._initializeAuth: ERROR: $e');
    } finally {
      _isLoading.value = false;
      notifyListeners();
    }
  }

  /// Register a new user
  Future<bool> register({
    required String email,
    required String username,
    required String password,
    required String role,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.register(
        email: email,
        username: username,
        password: password,
        role: role,
      );
      AnalyticsService.instance.logSignUp(method: 'email');

      // After successful registration, login the user
      return await login(email: email, password: password);
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Stage 1: Request OTP
  Future<bool> registerInit({
    required String email,
    required String role,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.registerInit(email: email, role: role);
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Stage 2: Verify OTP
  Future<bool> verifyOtp({
    required String email,
    required String otp,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.verifyOtp(email: email, otp: otp);
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Stage 1.5: Resend OTP
  Future<Map<String, dynamic>> resendOtp({
    required String email,
  }) async {
    return await _authService.resendOtp(email: email);
  }

  /// Stage 3: Complete registration and create account (with password)
  Future<bool> registerComplete({
    required String email,
    required String otp,
    required String password,
    String? username,
    bool marketingOptIn = false,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.registerComplete(
        email: email,
        otp: otp,
        password: password,
        username: username,
        marketingOptIn: marketingOptIn,
      );
      AnalyticsService.instance.logSignUp(method: 'email');

      // After successful registration, login the user
      return await login(email: email, password: password);
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Check username availability
  Future<Map<String, dynamic>> checkUsernameAvailability(String username) async {
    return await _authService.checkUsernameAvailability(username);
  }

  /// Login with email and password
  Future<bool> login({required String email, required String password}) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      final loginResponse = await _authService.login(
        email: email,
        password: password,
      );

      _user.value = loginResponse.user;
      if (loginResponse.isAdmin || loginResponse.role == 'admin') {
        _userRole.value = 'admin';
      } else {
        _userRole.value = loginResponse.role;
      }
      debugPrint(
        'DEBUG AuthProvider.login: loginResponse.role="${loginResponse.role}", _userRole="${_userRole.value}", isAdmin=$isAdmin',
      );
      _isAuthenticated.value = true;
      _isGuestMode.value = false;
      _isLoading.value = false;
      notifyListeners();
      _trackLogin('email');

      // Register FCM token with backend after successful login
      try {
        final firebaseService = FirebaseMessagingService();
        await firebaseService.registerTokenAfterLogin();
      } catch (e) {
        debugPrint('DEBUG AuthProvider.login: Error registering FCM token: $e');
      }

      // Refresh user data to get full profile (including email)
      await refreshUser();

      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isAuthenticated.value = false;
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Login with Google
  Future<bool> loginWithGoogle() async {
    debugPrint('DEBUG: AuthProvider.loginWithGoogle -> Triggered');
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      final loginResponse = await _authService.loginWithGoogle();

      _user.value = loginResponse.user;
      _userRole.value = loginResponse.role;
      _isAuthenticated.value = true;
      _isLoading.value = false;
      debugPrint(
        'DEBUG: AuthProvider.loginWithGoogle -> Success: authenticated as ${_user.value?.email}',
      );
      notifyListeners();
      _trackLogin('google');

      // Register FCM token with backend after successful login
      try {
        final firebaseService = FirebaseMessagingService();
        await firebaseService.registerTokenAfterLogin();
      } catch (e) {
        debugPrint('DEBUG AuthProvider.loginWithGoogle: Error registering FCM token: $e');
      }

      // Refresh user data to get full profile (including email)
      await refreshUser();

      return true;
    } catch (e) {
      final message = e.toString().replaceAll('Exception: ', '');
      final lower = message.toLowerCase();
      final isUserCancelled = lower.contains('googlesigninexceptioncode.canceled') ||
          lower.contains('cancelled') ||
          lower.contains('canceled by the user') ||
          lower.contains('activity is cancelled by the user');

      debugPrint('DEBUG: AuthProvider.loginWithGoogle -> Catching error: $message');
      // Cancel flow should silently stop loading without showing an error snackbar.
      _errorMessage.value = isUserCancelled ? null : message;
      _isAuthenticated.value = false;
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Login with Apple
  Future<bool> loginWithApple() async {
    debugPrint('DEBUG: AuthProvider.loginWithApple -> Triggered');
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      final loginResponse = await _authService.loginWithApple();

      _user.value = loginResponse.user;
      _userRole.value = loginResponse.role;
      _isAuthenticated.value = true;
      _isLoading.value = false;
      debugPrint(
        'DEBUG: AuthProvider.loginWithApple -> Success: authenticated as ${_user.value?.email}',
      );
      notifyListeners();
      _trackLogin('apple');

      // Register FCM token with backend after successful login
      try {
        final firebaseService = FirebaseMessagingService();
        await firebaseService.registerTokenAfterLogin();
      } catch (e) {
        debugPrint('DEBUG AuthProvider.loginWithApple: Error registering FCM token: $e');
      }

      // Refresh user data to get full profile (including email)
      await refreshUser();

      return true;
    } catch (e) {
      final message = e.toString().replaceAll('Exception: ', '');
      debugPrint('DEBUG: AuthProvider.loginWithApple -> Catching error: $message');

      _errorMessage.value = message.contains('Apple login cancelled') ? null : message;
      _isAuthenticated.value = false;
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Logout user
  Future<void> logout() async {
    _isLoading.value = true;
    notifyListeners();

    try {
      // Run FCM deactivation and refresh-token revoke together; then clear storage.
      // Google Sign-In is not awaited in wipe so the UI is not blocked on Play Services.
      await Future.wait<void>([
        FirebaseMessagingService().deactivateCurrentDevice(),
        _authService.postLogoutToServer(),
      ]);
    } catch (e) {
      debugPrint('DEBUG AuthProvider.logout: $e');
    } finally {
      try {
        await _authService.wipeLocalSessionAfterLogout();
      } catch (e) {
        debugPrint('DEBUG AuthProvider.logout: local wipe: $e');
      }
      _user.value = null;
      _isAuthenticated.value = false;
      _isGuestMode.value = false;
      _userRole.value = 'customer';
      _errorMessage.value = null;
      _isLoading.value = false;
      notifyListeners();
      AnalyticsService.instance.setUserId(null);
      AnalyticsService.instance.setUserType(null);
    }
  }

  /// Log the `login` event and attach the internal user id / role to
  /// Analytics. Never uses email or other PII.
  void _trackLogin(String method) {
    final analytics = AnalyticsService.instance;
    analytics.logLogin(method: method);
    analytics.setUserId(_user.value?.id);
    analytics.setUserType(_userRole.value);
  }

  /// Clear error message
  void clearError() {
    _errorMessage.value = null;
    notifyListeners();
  }

  /// Skip login and enter guest mode
  void skipLogin() {
    _isGuestMode.value = true;
    _isAuthenticated.value = false;
    _user.value = null;
    _userRole.value = 'customer';
    notifyListeners();
  }

  /// Save the marketing email choice (sign-up prompt or settings toggle).
  /// Returns false if the request failed.
  Future<bool> setMarketingConsent({
    required bool optIn,
    required String source,
  }) async {
    try {
      final user = await _authService.setMarketingConsent(
        optIn: optIn,
        source: source,
      );
      _user.value = user;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('DEBUG AuthProvider.setMarketingConsent failed: $e');
      return false;
    }
  }

  /// Refresh user data
  Future<void> refreshUser() async {
    try {
      final user = await _authService.getCurrentUser();
      if (user != null) {
        _user.value = user;
        notifyListeners();
      } else {
        // Refresh token was rejected -> AuthService already wiped the session.
        if (!await _authService.isLoggedIn()) {
          debugPrint('DEBUG AuthProvider.refreshUser: session ended, logging out');
          await logout();
          return;
        }
        // If getting user from network failed but didn't throw an auth error,
        // we might be offline. Let's see if we have them cached.
        final cachedUser = await _authService.getStoredUser();
        if (cachedUser != null) {
          _user.value = cachedUser;
          notifyListeners();
        }
      }
    } catch (e) {
      // Only logout if it's explicitly an unauthorized error, otherwise keep current session alive
      final errorStr = e.toString().toLowerCase();
      if ((errorStr.contains('401') || errorStr.contains('unauthorized')) &&
          !await _authService.isLoggedIn()) {
        // The refresh attempt already ended the session (refresh token rejected).
        debugPrint('DEBUG AuthProvider.refreshUser: Unauthorized and session gone, logging out... ($e)');
        await logout();
      } else {
        debugPrint('DEBUG AuthProvider.refreshUser: Non-auth error while refreshing user, preserving session ($e)');
      }
    }
  }

  /// Request password reset OTP
  Future<bool> requestPasswordResetOtp({required String email}) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.requestPasswordResetOtp(email: email);
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Verify password reset OTP
  Future<bool> verifyPasswordResetOtp({
    required String email,
    required String otp,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.verifyPasswordResetOtp(email: email, otp: otp);
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Confirm password reset with OTP
  Future<bool> confirmPasswordReset({
    required String email,
    required String otp,
    required String password,
    required String confirmPassword,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.confirmPasswordReset(
        email: email,
        otp: otp,
        password: password,
        confirmPassword: confirmPassword,
      );
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Request forgot password email
  Future<bool> forgotPassword({required String email}) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.passwordReset(email: email);
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Update current user profile
  Future<bool> updateProfile({
    String? username,
    String? firstName,
    String? lastName,
    String? email,
    File? imageFile,
    String? avatarUrl,
  }) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      final updatedUser = await _authService.updateProfile(
        username: username,
        firstName: firstName,
        lastName: lastName,
        email: email,
        imageFile: imageFile,
        avatarUrl: avatarUrl,
      );
      
      // Update local state with the returned user, 
      // but if the backend hasn't implemented avatarUrl yet, 
      // ensure we keep the local selection.
      _user.value = updatedUser;
      if (avatarUrl != null && _user.value != null) {
        _user.value = _user.value!.copyWith(
          profile: _user.value!.profile?.copyWith(
            profilePicture: ImageVariants(medium: avatarUrl, large: avatarUrl),
          ) ?? UserProfile(
            role: _userRole.value,
            profilePicture: ImageVariants(medium: avatarUrl, large: avatarUrl),
          ),
        );
      }
      
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Stage 1: Initialize account deletion (Request OTP)
  Future<bool> deleteAccountInit() async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.initDeleteAccount();
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }

  /// Stage 2: Delete current user account (Verify OTP and Delete)
  Future<bool> deleteAccount({required String otp}) async {
    _isLoading.value = true;
    _errorMessage.value = null;
    notifyListeners();

    try {
      await _authService.deleteAccount(otp: otp);
      _user.value = null;
      _isAuthenticated.value = false;
      _userRole.value = 'customer';
      _isLoading.value = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage.value = e.toString().replaceAll('Exception: ', '');
      _isLoading.value = false;
      notifyListeners();
      return false;
    }
  }
}
