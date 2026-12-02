import 'package:get/get.dart';
import 'package:flutter/material.dart';
import '../design/app_colors.dart';
import '../providers/auth_provider.dart';
import '../routes/app_routes.dart';
import '../services/onboarding_service.dart';

/// Screen that checks onboarding status and routes accordingly
class OnboardingCheckScreen extends StatefulWidget {
  const OnboardingCheckScreen({super.key});

  @override
  State<OnboardingCheckScreen> createState() => _OnboardingCheckScreenState();
}

class _OnboardingCheckScreenState extends State<OnboardingCheckScreen> {
  final AuthProvider _authProvider = AuthProvider();
  final OnboardingService _onboardingService = OnboardingService();

  @override
  void initState() {
    super.initState();
    _checkOnboardingAndAuth();
  }

  Future<void> _checkOnboardingAndAuth() async {
    // Wait for AuthProvider to finish initializing. This used to give up after
    // 2s, which on a slow network/server routed logged-in users to the login
    // screen while the token refresh was still in flight. A cached session
    // resolves instantly; the cap only bounds the uncached network path.
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (_authProvider.isLoading && DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    // Check if user has completed onboarding
    final hasCompletedOnboarding = await _onboardingService
        .hasCompletedOnboarding();

    // Check authentication status
    final isAuthenticated = _authProvider.isAuthenticated;

    if (mounted) {
      if (!hasCompletedOnboarding) {
        Get.offNamed(AppRoutes.onboarding);
      } else if (isAuthenticated) {
        if (_authProvider.isAdmin) {
          Get.offNamed(AppRoutes.adminHome);
        } else {
          Get.offNamed(AppRoutes.home);
        }
      } else {
        Get.offNamed(AppRoutes.login);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.background,
                    AppColors.surface,
                    AppColors.background,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: CircularProgressIndicator(
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }
}
