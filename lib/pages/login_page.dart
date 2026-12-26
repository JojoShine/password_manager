import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../services/secure_storage_service.dart';
import '../services/settings_service.dart';
import '../services/theme_service.dart';
import '../theme/internal_ui_theme.dart';
import '../widgets/theme_toggle_button.dart';

/// 登录页面
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with TickerProviderStateMixin {
  final AuthService _authService = AuthService.instance;
  final _formKey = GlobalKey<FormState>();

  // 控制器
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // 状态变量
  bool _isFirstLaunch = true;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _errorMessage = '';

  // 动画控制器
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _checkFirstLaunch();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  /// 初始化动画
  void _initializeAnimations() {
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));
    _animationController.forward();
  }

  /// 检查是否首次启动
  Future<void> _checkFirstLaunch() async {
    try {
      final isFirst = await _authService.isFirstLaunch();
      final hasPassword = await _authService.hasMasterPassword();

      setState(() {
        _isFirstLaunch = isFirst || !hasPassword;
      });

      // 检查是否处于锁定状态
      if (!isFirst && hasPassword && _authService.isLockedOut()) {
        final remainingTime = _authService.getRemainingLockoutTime();
        _showError('账户已被锁定，请${remainingTime}分钟后再试');
      }
    } catch (e) {
      _showError('初始化失败：$e');
    }
  }

  /// 显示错误信息
  void _showError(String message) {
    setState(() {
      _errorMessage = message;
    });

    // 震动反馈
    HapticFeedback.lightImpact();

    // 对于锁定信息，延长显示时间到10秒
    final isLockoutMessage = message.contains('锁定') || message.contains('分钟');
    Future.delayed(Duration(seconds: isLockoutMessage ? 10 : 3), () {
      if (mounted) {
        setState(() {
          _errorMessage = '';
        });
      }
    });
  }

  /// 处理登录
  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      if (_isFirstLaunch) {
        // 首次设置主密码
        await _authService.setMasterPassword(
          _passwordController.text,
          _confirmPasswordController.text,
        );

        HapticFeedback.mediumImpact();
      } else {
        // 验证主密码
        final isValid =
            await _authService.verifyMasterPassword(_passwordController.text);

        if (isValid) {
          HapticFeedback.mediumImpact();
        } else {
          // 获取失败尝试信息
          final attemptInfo = _authService.getFailedAttemptInfo();
          final remainingAttempts =
              attemptInfo['maxAttempts'] - attemptInfo['failedAttempts'];

          if (attemptInfo['isLockedOut']) {
            _showError('账户已被锁定，请${attemptInfo['remainingLockoutTime']}分钟后再试');
          } else {
            _showError('密码错误，还剩$remainingAttempts次尝试机会');
          }
        }
      }
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// 验证密码
  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return '请输入密码';
    }

    return _isFirstLaunch ? AuthService.newMasterPasswordError(value) : null;
  }

  /// 验证确认密码
  String? _validateConfirmPassword(String? value) {
    if (!_isFirstLaunch) return null;

    if (value == null || value.isEmpty) {
      return '请确认密码';
    }

    if (value != _passwordController.text) {
      return '两次输入的密码不一致';
    }

    return null;
  }

  /// 获取密码强度颜色
  Color _getPasswordStrengthColor(String password) {
    final strength = AuthService.validatePasswordStrength(password);
    final score = strength['score'] as int;

    if (score >= 4) return Colors.green;
    if (score >= 3) return Colors.orange;
    if (score >= 2) return Colors.yellow[700]!;
    return Colors.red;
  }

  /// 获取密码强度文字
  String _getPasswordStrengthText(int score) {
    switch (score) {
      case 0:
      case 1:
        return '弱';
      case 2:
        return '一般';
      case 3:
        return '强';
      case 4:
        return '很强';
      default:
        return '弱';
    }
  }

  /// 构建密码强度指示器
  Widget _buildPasswordStrengthIndicator() {
    if (!_isFirstLaunch) return const SizedBox.shrink();

    final password = _passwordController.text;
    if (password.isEmpty) return const SizedBox.shrink();

    final strength = AuthService.validatePasswordStrength(password);
    final score = strength['score'] as int;
    final suggestions = strength['suggestions'] as List<String>;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              '密码强度：',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: LinearProgressIndicator(
                value: score / 4,
                backgroundColor: Theme.of(context).colorScheme.outline,
                valueColor: AlwaysStoppedAnimation<Color>(
                  _getPasswordStrengthColor(password),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _getPasswordStrengthText(score),
              style: TextStyle(
                fontSize: 12,
                color: _getPasswordStrengthColor(password),
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...suggestions.map((suggestion) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• ',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        suggestion,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.instance,
        SettingsService.instance,
      ]),
      builder: (context, child) {
        return InternalUiTheme(
          child: Builder(
              builder: (context) => Scaffold(
                    body: Stack(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            image: DecorationImage(
                              image:
                                  SettingsService.instance.hasCustomBackground
                                      ? FileImage(File(SettingsService.instance
                                          .getBackgroundImagePath()))
                                      : const AssetImage('assets/bg.png')
                                          as ImageProvider,
                              fit: BoxFit.cover,
                              opacity:
                                  ThemeService.instance.isDark ? 0.34 : 0.24,
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: ThemeService.instance.isDark
                                  ? [
                                      InternalUiTokens.darkBackground,
                                      const Color(0xFF1B1915),
                                      InternalUiTokens.darkSurface,
                                      InternalUiTokens.darkBackground,
                                    ]
                                  : [
                                      InternalUiTokens.background,
                                      const Color(0xFFF1E8D5),
                                      InternalUiTokens.weakBackground,
                                      InternalUiTokens.background,
                                    ],
                              stops: const [0.0, 0.3, 0.7, 1.0],
                            ),
                          ),
                          child: Container(
                            // 额外的遮罩层，确保文字可读性
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: ThemeService.instance.isDark
                                    ? [
                                        Colors.black.withOpacity(0.3),
                                        Colors.transparent,
                                        Colors.black.withOpacity(0.4),
                                      ]
                                    : [
                                        Colors.transparent,
                                        Colors.transparent,
                                        Colors.transparent,
                                      ],
                                stops: const [0.0, 0.5, 1.0],
                              ),
                            ),
                            child: SafeArea(
                              child: FadeTransition(
                                opacity: _fadeAnimation,
                                child: Center(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(24.0),
                                    child: Form(
                                      key: _formKey,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          // 应用图标和标题
                                          _buildHeader(),

                                          const SizedBox(height: 40),

                                          // 说明文字 - 限制宽度
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                                maxWidth: 400),
                                            child: _buildDescription(),
                                          ),

                                          const SizedBox(height: 32),

                                          // 输入字段区域 - 限制宽度
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                                maxWidth: 400),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                // 密码输入框
                                                _buildPasswordField(),

                                                // 确认密码输入框（仅首次设置时显示）
                                                if (_isFirstLaunch) ...[
                                                  const SizedBox(height: 16),
                                                  _buildConfirmPasswordField(),
                                                ],

                                                // 密码强度指示器
                                                _buildPasswordStrengthIndicator(),

                                                const SizedBox(height: 24),

                                                // 错误信息
                                                if (_errorMessage
                                                    .isNotEmpty) ...[
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            12),
                                                    decoration: BoxDecoration(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .error
                                                          .withOpacity(0.9),
                                                      borderRadius:
                                                          BorderRadius.zero,
                                                      border: Border.all(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .error,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      _errorMessage,
                                                      style: TextStyle(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onError,
                                                        fontSize: 14,
                                                      ),
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 16),
                                                ],

                                                // 登录按钮
                                                _buildLoginButton(),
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
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Opacity(
                              opacity:
                                  ThemeService.instance.isDark ? 0.08 : 0.12,
                              child: GridPaper(
                                color: Theme.of(context).colorScheme.outline,
                                interval: 32,
                                divisions: 2,
                                subdivisions: 1,
                              ),
                            ),
                          ),
                        ),
                        // 主题切换按钮
                        const Positioned(
                          top: 50,
                          right: 20,
                          child: ThemeToggleButton(),
                        ),
                      ],
                    ),
                  )),
        );
      },
    );
  }

  /// 构建头部
  Widget _buildHeader() {
    return Column(
      children: [
        // 主图标容器
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.zero,
            border: Border.all(
              color: Theme.of(context).colorScheme.outline,
              width: Theme.of(context).brightness == Brightness.dark ? 1 : 2,
            ),
            boxShadow: Theme.of(context).brightness == Brightness.dark
                ? null
                : const [
                    BoxShadow(
                      color: InternalUiTokens.border,
                      blurRadius: 0,
                      offset: Offset(5, 5),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.zero,
            child: _buildLogoImage(),
          ),
        ),
        const SizedBox(height: 24),
        // 应用标题
        Text(
          SettingsService.instance.appTitle,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 28,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        // 副标题
        Text(
          '安全保护您的数字生活',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 16,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 8),
        // 装饰性分割线
        Container(
          width: 60,
          height: 2,
          color: Theme.of(context).colorScheme.secondary,
        ),
      ],
    );
  }

  /// 构建描述文字
  Widget _buildDescription() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: Theme.of(context).colorScheme.outline,
          width: Theme.of(context).brightness == Brightness.dark ? 1 : 2,
        ),
        boxShadow: Theme.of(context).brightness == Brightness.dark
            ? null
            : const [
                BoxShadow(
                  color: InternalUiTokens.border,
                  blurRadius: 0,
                  offset: Offset(4, 4),
                ),
              ],
      ),
      child: Column(
        children: [
          // 图标容器
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: Theme.of(context).colorScheme.outline,
                width: Theme.of(context).brightness == Brightness.dark ? 1 : 2,
              ),
            ),
            child: Icon(
              _isFirstLaunch ? Icons.settings_applications : Icons.lock,
              color: Theme.of(context).colorScheme.primary,
              size: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _isFirstLaunch ? '设置主密码' : '解锁应用',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _isFirstLaunch
                ? '请设置一个强密码来保护您的所有账户信息。主密码是访问应用的唯一凭证，请务必牢记。'
                : '请输入主密码来解锁应用。为了您的安全，请确保周围环境安全。',
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
              letterSpacing: 0.3,
            ),
            textAlign: TextAlign.center,
          ),
          if (SecureStorageService.instance.usesDesktopVault) ...[
            const SizedBox(height: 12),
            Text(
              '桌面密码库将在解锁后加密。使用云同步前，请先升级所有设备并停止旧版写入同一目录。所有设备使用相同主密码。',
              style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  /// 构建密码输入框
  Widget _buildPasswordField() {
    return TextFormField(
      controller: _passwordController,
      obscureText: _obscurePassword,
      validator: _validatePassword,
      onChanged: (_) => setState(() {}), // 触发密码强度更新
      onFieldSubmitted: (_) {
        if (_isFirstLaunch) {
          // 如果是首次设置，且确认密码框存在，跳转到确认密码框
          FocusScope.of(context).nextFocus();
        } else {
          // 否则直接触发登录
          _handleLogin();
        }
      },
      textInputAction:
          _isFirstLaunch ? TextInputAction.next : TextInputAction.go,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 16,
      ),
      decoration: InputDecoration(
        labelText: _isFirstLaunch ? '设置主密码' : '主密码',
        hintText: _isFirstLaunch ? '至少 6 个字符，可使用纯数字' : '请输入主密码',
        prefixIcon: Icon(
          Icons.lock,
          color: Theme.of(context).colorScheme.primary,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            _obscurePassword ? Icons.visibility : Icons.visibility_off,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onPressed: () {
            setState(() {
              _obscurePassword = !_obscurePassword;
            });
          },
        ),
      ),
    );
  }

  /// 构建确认密码输入框
  Widget _buildConfirmPasswordField() {
    return TextFormField(
      controller: _confirmPasswordController,
      obscureText: _obscureConfirmPassword,
      validator: _validateConfirmPassword,
      onFieldSubmitted: (_) => _handleLogin(),
      textInputAction: TextInputAction.go,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 16,
      ),
      decoration: InputDecoration(
        labelText: '确认主密码',
        hintText: '请再次输入密码',
        prefixIcon: Icon(
          Icons.lock_outline,
          color: Theme.of(context).colorScheme.primary,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            _obscureConfirmPassword ? Icons.visibility : Icons.visibility_off,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onPressed: () {
            setState(() {
              _obscureConfirmPassword = !_obscureConfirmPassword;
            });
          },
        ),
      ),
    );
  }

  /// 构建登录按钮
  Widget _buildLoginButton() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.zero,
        boxShadow: Theme.of(context).brightness == Brightness.dark
            ? null
            : const [
                BoxShadow(
                  color: InternalUiTokens.border,
                  blurRadius: 0,
                  offset: Offset(4, 4),
                ),
              ],
      ),
      child: ElevatedButton(
        onPressed: _isLoading ? null : _handleLogin,
        style: ElevatedButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.primary,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape: InternalUiTheme.dialogShape(context),
          elevation: 0,
        ),
        child: _isLoading
            ? const SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                _isFirstLaunch ? '创建主密码' : '解锁应用',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  letterSpacing: 0.5,
                ),
              ),
      ),
    );
  }

  /// 构建Logo图片显示
  Widget _buildLogoImage() {
    final logoPath = SettingsService.instance.getLogoImagePath();

    if (SettingsService.instance.hasCustomLogo) {
      // 显示自定义logo
      return Image.file(
        File(logoPath),
        width: 50,
        height: 50,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Icon(
            Icons.security,
            color: Colors.white,
            size: 50,
          );
        },
      );
    } else {
      // 显示默认logo
      return Image.asset(
        logoPath,
        width: 50,
        height: 50,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Icon(
            Icons.security,
            color: Colors.white,
            size: 50,
          );
        },
      );
    }
  }
}
