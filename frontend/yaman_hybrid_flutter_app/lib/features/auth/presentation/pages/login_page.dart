import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:connectivity_plus/connectivity_plus.dart' show Connectivity, ConnectivityResult;

import '../../../../generated/app_localizations.dart';
import '../../../../core/providers/locale_provider.dart';
import '../../../../shared/widgets/custom_text_field.dart';
import '../../../../shared/widgets/language_toggle_button.dart';
import '../../../../core/services/biometric_service.dart';
import '../../../../core/services/local_auth_storage.dart';
import '../../../../core/mock/mock_auth_repository.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoading = false;
  bool _rememberMe = false;
  bool _offlineMode = false;
  bool _obscurePassword = true;
  bool _isBiometricAvailable = false;
  bool _hasLocalSession = false;
  String? _cachedUsername;
  bool _isConnected = true;

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  final _biometricService = BiometricService();
  final _localAuthStorage = LocalAuthStorage();
  final Connectivity _connectivity = Connectivity();
  StreamSubscription? _connectivitySubscription; // Handle both old and new connectivity_plus API

  @override
  void initState() {
    super.initState();
    _setupAnimations();
    _initializeAuth();
    _checkConnectivity();
  }

  void _setupAnimations() {
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _animationController, curve: Curves.easeInOut));

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic));

    _animationController.forward();
  }

  /// تهيئة خدمات المصادقة
  Future<void> _initializeAuth() async {
    try {
      // تهيئة التخزين المحلي
      await _localAuthStorage.initialize();

      // التحقق من توفر البصمات
      final biometricAvailable = await _biometricService.canCheckBiometrics();

      // التحقق من الجلسة المحفوظة
      final hasSession = await _localAuthStorage.hasLocalSession();
      final cachedUsername = await _localAuthStorage.getCachedUsername();

      if (mounted) {
        setState(() {
          _isBiometricAvailable = biometricAvailable;
          _hasLocalSession = hasSession;
          _cachedUsername = cachedUsername;
        });
      }
    } catch (e) {
      debugPrint('خطأ في تهيئة المصادقة: $e');
    }
  }

  /// التحقق من الاتصال بالإنترنت
  void _checkConnectivity() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((dynamic result) {
      if (mounted) {
        setState(() {
          // Handle both old (ConnectivityResult) and new (List<ConnectivityResult>) API
          try {
            if (result is List) {
              // New API (6.0+): returns List<ConnectivityResult>
              _isConnected = !(result as List<ConnectivityResult>).contains(
                ConnectivityResult.none,
              );
            } else {
              // Old API (5.0.x): returns ConnectivityResult
              _isConnected = result != ConnectivityResult.none;
            }
          } catch (e) {
            debugPrint('خطأ في التحقق من الاتصال: $e');
            _isConnected = true; // Default to connected if there's an error
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  /// Normal login handler (username + password)
  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    if (!mounted) return;
    
    final noStoredAccountMsg = AppLocalizations.of(context)!.noStoredAccount;
    final invalidCredentialsMsg = AppLocalizations.of(context)!.invalidCredentials;
    final loginFailedMsg = AppLocalizations.of(context)!.loginFailed;

    setState(() {
      _isLoading = true;
    });

    try {
      await _localAuthStorage.clearSession();

      if (_offlineMode) {
        final sessionData = await _localAuthStorage.getSessionData();
        if (sessionData == null) {
          if (mounted) {
            setState(() {
              _isLoading = false;
            });
            _showErrorSnackBar(noStoredAccountMsg);
          }
          return;
        }

        if (!mounted) return;

        setState(() {
          _isLoading = false;
        });

        _navigateByRole(sessionData.role);
        return;
      }

      final username = _usernameController.text.trim();
      final password = _passwordController.text.trim();

      final mockAuthRepository = MockAuthRepository();
      final user = await mockAuthRepository.login(username, password);

      if (_rememberMe) {
        final sessionData = LocalSessionData(
          username: username,
          password: password,
          email: user.email,
          userId: user.id.toString(),
          authToken: user.token,
          role: user.role,
          lastLoginTime: DateTime.now(),
          useBiometric: false,
        );
        await _localAuthStorage.saveSessionData(sessionData);
      }

      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      _navigateByRole(user.role);
    } on MockAuthException {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _showErrorSnackBar(invalidCredentialsMsg);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _showErrorSnackBar('$loginFailedMsg: $e');
      }
    }
  }

  void _navigateByRole(String role) {
    context.go('/role-selection');
  }

  /// Offline login using saved data
  Future<void> _handleOfflineLogin() async {
    final noStoredAccountMsg = AppLocalizations.of(context)!.noStoredAccount;
    final offlineLoginSuccessMsg = AppLocalizations.of(context)!.offlineLoginSuccess;
    final offlineLoginFailedMsg = AppLocalizations.of(context)!.offlineLoginFailed;
    
    final sessionData = await _localAuthStorage.getSessionData();
    if (sessionData == null) {
      _showErrorSnackBar(noStoredAccountMsg);
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await Future.delayed(const Duration(seconds: 1));

      if (mounted) {
        setState(() {
          _isLoading = true;
        });

        _showSuccessSnackBar(offlineLoginSuccessMsg);

        await _localAuthStorage.updateLastLoginTime();

        Future.microtask(() {
          if (mounted) _navigateByRole(sessionData.role);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _showErrorSnackBar('$offlineLoginFailedMsg: $e');
      }
    }
  }

  /// Biometric login
  Future<void> _handleBiometricLogin() async {
    final noStoredAccountBiometricMsg = AppLocalizations.of(context)!.noStoredAccountBiometric;
    final biometricReasonMsg = AppLocalizations.of(context)!.biometricReason;
    final biometricSuccessMsg = AppLocalizations.of(context)!.biometricSuccess;
    final biometricCancelledMsg = AppLocalizations.of(context)!.biometricCancelled;
    final biometricLockedMsg = AppLocalizations.of(context)!.biometricLocked;
    final biometricNotEnrolledMsg = AppLocalizations.of(context)!.biometricNotEnrolled;
    final biometricNotAvailableMsg = AppLocalizations.of(context)!.biometricNotAvailable;
    final biometricFailedMsg = AppLocalizations.of(context)!.biometricFailed;
    
    try {
      final sessionData = await _localAuthStorage.getSessionData();
      if (sessionData == null) {
        _showErrorSnackBar(noStoredAccountBiometricMsg);
        return;
      }

      final authenticated = await _biometricService.authenticate(
        localizedReason: biometricReasonMsg,
      );

      if (authenticated) {
        setState(() {
          _isLoading = true;
        });

        await Future.delayed(const Duration(seconds: 1));

        if (mounted) {
          setState(() {
            _isLoading = false;
          });

          _showSuccessSnackBar(biometricSuccessMsg);

          await _localAuthStorage.updateLastLoginTime();

          Future.microtask(() {
            if (mounted) _navigateByRole(sessionData.role);
          });
        }
      }
    } on BiometricUserCanceledException {
      debugPrint(biometricCancelledMsg);
    } on BiometricLockedException {
      _showErrorSnackBar(biometricLockedMsg);
    } on BiometricNotEnrolledException {
      _showErrorSnackBar(biometricNotEnrolledMsg);
    } on BiometricNotAvailableException {
      _showErrorSnackBar(biometricNotAvailableMsg);
    } catch (e) {
      _showErrorSnackBar('$biometricFailedMsg: $e');
    }
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showForgotPasswordDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.forgotPasswordTitle),
        content: Text(AppLocalizations.of(context)!.forgotPasswordDisabled),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isRTL = locale.isRTL;

    return Directionality(
      textDirection: locale.textDirection,
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Theme.of(context).colorScheme.primary,
                Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                Theme.of(context).colorScheme.surface,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: Card(
                      elevation: 8,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Language Toggle Button
                            Align(
                              alignment: isRTL ? Alignment.centerLeft : Alignment.centerRight,
                              child: const LanguageToggleButton(),
                            ),

                            const SizedBox(height: 16),

                            // App Logo and Title
                            Hero(
                              tag: 'app-logo',
                              child: SvgPicture.asset(
                                'assets/images/logo.svg',
                                height: 120,
                                width: 120,
                              ),
                            ),

                            const SizedBox(height: 16),

                            Text(
                              AppLocalizations.of(context)!.welcome,
                              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.7),
                              ),
                            ),

                            const SizedBox(height: 32),

                            // Offline Indicator
                            if (!_isConnected)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: const BoxDecoration(
                                  color: Color.fromARGB(51, 255, 152, 0),
                                  borderRadius: BorderRadius.all(Radius.circular(8)),
                                  border: Border(
                                    top: BorderSide(color: Colors.orange, width: 1),
                                    bottom: BorderSide(color: Colors.orange, width: 1),
                                    left: BorderSide(color: Colors.orange, width: 1),
                                    right: BorderSide(color: Colors.orange, width: 1),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.wifi_off, color: Colors.orange, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.of(context)!.noInternet,
                                        style: const TextStyle(color: Colors.orange, fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            if (!_isConnected) const SizedBox(height: 16),

                            // Login Form
                            Form(
                              key: _formKey,
                              child: Column(
                                children: [
                                  // Username Field
                                  CustomTextField(
                                    controller: _usernameController,
                                    labelText: AppLocalizations.of(context)!.username,
                                    prefixIcon: Icons.person_outline,
                                    keyboardType: TextInputType.text,
                                    textInputAction: TextInputAction.next,
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return AppLocalizations.of(context)!.usernameRequired;
                                      }
                                      if (value.length < 3) {
                                        return AppLocalizations.of(context)!.usernameMinLength;
                                      }
                                      return null;
                                    },
                                  ),

                                  const SizedBox(height: 16),

                                  // Password Field
                                  CustomTextField(
                                    controller: _passwordController,
                                    labelText: AppLocalizations.of(context)!.password,
                                    prefixIcon: Icons.lock_outline,
                                    obscureText: _obscurePassword,
                                    textInputAction: TextInputAction.done,
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _obscurePassword = !_obscurePassword;
                                        });
                                      },
                                    ),
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return AppLocalizations.of(context)!.passwordRequired;
                                      }
                                      if (value.length < 6) {
                                        return AppLocalizations.of(context)!.passwordMinLength;
                                      }
                                      return null;
                                    },
                                    onSubmitted: (_) => _handleLogin(),
                                  ),

                                  const SizedBox(height: 16),

                                  // Remember Me and Forgot Password
                                  Row(
                                    children: [
                                      Checkbox(
                                        value: _rememberMe,
                                        onChanged: (value) {
                                          setState(() {
                                            _rememberMe = value ?? false;
                                          });
                                        },
                                      ),
                                      Expanded(
                                        child: Text(
                                          AppLocalizations.of(context)!.rememberMe,
                                          style: Theme.of(context).textTheme.bodyMedium,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Flexible(
                                        child: TextButton(
                                          onPressed: _showForgotPasswordDialog,
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          child: Text(
                                            AppLocalizations.of(context)!.forgotPassword,
                                            style: const TextStyle(color: Colors.blue, fontSize: 12),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 12),

                                  // Offline Mode Checkbox
                                  Row(
                                    children: [
                                      Checkbox(
                                        value: _offlineMode,
                                        onChanged: (value) {
                                          setState(() {
                                            _offlineMode = value ?? false;
                                          });
                                        },
                                      ),
                                      Text(
                                        AppLocalizations.of(context)!.offlineMode,
                                        style: Theme.of(context).textTheme.bodyMedium,
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 24),

                                  // Login Button
                                  SizedBox(
                                    width: double.infinity,
                                    height: 48,
                                    child: ElevatedButton(
                                      onPressed: _isLoading ? null : _handleLogin,
                                      child: _isLoading
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                valueColor: AlwaysStoppedAnimation<Color>(
                                                  Colors.white,
                                                ),
                                              ),
                                            )
                                          : Text(AppLocalizations.of(context)!.login),
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  // Divider
                                  Row(
                                    children: [
                                      const Expanded(child: Divider(thickness: 1)),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                        child: Text(
                                          AppLocalizations.of(context)!.or,
                                          style: Theme.of(context).textTheme.bodySmall,
                                        ),
                                      ),
                                      const Expanded(child: Divider(thickness: 1)),
                                    ],
                                  ),

                                  const SizedBox(height: 16),

                                  // Biometric Login Button
                                  if (_isBiometricAvailable) ...[
                                    SizedBox(
                                      width: double.infinity,
                                      height: 48,
                                      child: OutlinedButton.icon(
                                        onPressed: _isLoading ? null : _handleBiometricLogin,
                                        icon: const Icon(Icons.fingerprint),
                                        label: Text(AppLocalizations.of(context)!.loginWithBiometric),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                  ],

                                  // Offline Login Button
                                  if (_hasLocalSession && !_isConnected) ...[
                                    SizedBox(
                                      width: double.infinity,
                                      height: 48,
                                      child: OutlinedButton.icon(
                                        onPressed: _isLoading ? null : _handleOfflineLogin,
                                        icon: const Icon(Icons.cloud_off),
                                        label: Text('${AppLocalizations.of(context)!.offlineLoginAs} $_cachedUsername'),
                                      ),
                                    ),
                                  ],

                                  const SizedBox(height: 24),

                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        AppLocalizations.of(context)!.noAccount,
                                        style: Theme.of(context).textTheme.bodyMedium,
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          context.go('/register');
                                        },
                                        child: Text(AppLocalizations.of(context)!.register),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
