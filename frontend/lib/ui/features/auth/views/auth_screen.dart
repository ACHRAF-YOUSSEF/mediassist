import 'package:flutter/material.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../../domain/models/models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/clinical_surfaces.dart';
import '../view_models/auth_view_model.dart';

class AuthScreen extends StatefulWidget {
  final AuthViewModel? viewModel;
  final AuthRepository? authRepository;
  final ApiService? apiService;
  final VoidCallback? onAuthenticated;

  const AuthScreen({
    super.key,
    this.viewModel,
    this.authRepository,
    this.apiService,
    this.onAuthenticated,
  }) : assert(
         viewModel != null || authRepository != null || apiService != null,
         'One of viewModel, authRepository, or apiService must be provided.',
       );

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const double _wideBreakpoint = 900;

  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailController = TextEditingController();
  late final TextEditingController _serverUrlController;
  late final AuthViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? _createDefaultViewModel();
    _serverUrlController = TextEditingController(
      text: _viewModel.initialBaseUrl,
    );
  }

  AuthViewModel _createDefaultViewModel() {
    final repo =
        widget.authRepository ?? AuthRepository(apiService: widget.apiService!);
    return AuthViewModel(authRepository: repo);
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _emailController.dispose();
    _serverUrlController.dispose();
    if (_ownsViewModel) {
      _viewModel.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final success = await _viewModel.submit(
      username: _usernameController.text,
      password: _passwordController.text,
      email: _emailController.text,
      serverUrl: _serverUrlController.text,
    );
    if (success && mounted) {
      widget.onAuthenticated?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);

    return Scaffold(
      backgroundColor: tokens.canvasBackground,
      body: ClinicalAmbientBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= _wideBreakpoint;
              return Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(isWide ? 32 : 16),
                  child: isWide
                      ? _buildWideLayout(context)
                      : _buildCompactLayout(context),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1000),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: tokens.subtleBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.08),
              blurRadius: 32,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 11,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.heroGradientStart,
                            gradient: tokens.heroGradient,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 12,
                        child: ColoredBox(color: tokens.cardBackground),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(flex: 11, child: _AuthHeroShowcase()),
                  Expanded(
                    flex: 12,
                    child: Material(
                      color: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: ListenableBuilder(
                          listenable: _viewModel,
                          builder: (context, _) =>
                              _buildForm(context, isCompact: false),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactLayout(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: tokens.subtleBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.07),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Material(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ListenableBuilder(
              listenable: _viewModel,
              builder: (context, _) => _buildForm(context, isCompact: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, {required bool isCompact}) {
    final isRegister = _viewModel.isRegister;
    final submitting = _viewModel.submitting;
    final errorMessage = _viewModel.errorMessage;

    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _AuthCardHeader()),
                SizedBox(width: 12),
                ThemeModeCycleButton(),
              ],
            ),
            SizedBox(height: isCompact ? 16 : 22),
            Semantics(
              container: true,
              label: 'Authentication mode',
              child: SegmentedButton<bool>(
                key: const Key('auth_mode_toggle'),
                segments: const [
                  ButtonSegment<bool>(
                    value: false,
                    label: Text('Login'),
                    icon: Icon(Icons.login_rounded),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    label: Text('Register'),
                    icon: Icon(Icons.person_add_rounded),
                  ),
                ],
                selected: {isRegister},
                onSelectionChanged: submitting
                    ? null
                    : (values) => _viewModel.setIsRegister(values.first),
              ),
            ),
            SizedBox(height: isCompact ? 14 : 20),
            TextFormField(
              key: const Key('auth_username_field'),
              controller: _usernameController,
              autofillHints: const [AutofillHints.username],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Username',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              validator: _viewModel.validateUsername,
            ),
            const SizedBox(height: 12),
            if (isRegister) ...[
              TextFormField(
                key: const Key('auth_email_field'),
                controller: _emailController,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Email (optional)',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 12),
            ],
            _buildPasswordField(isRegister: isRegister),
            if (errorMessage != null) ...[
              const SizedBox(height: 12),
              _AuthErrorBanner(message: errorMessage),
            ],
            SizedBox(height: isCompact ? 14 : 20),
            FilledButton.icon(
              key: const Key('auth_submit_button'),
              onPressed: submitting ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 50),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
              ),
              icon: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      isRegister
                          ? Icons.person_add_alt_1_rounded
                          : Icons.login_rounded,
                    ),
              label: Text(isRegister ? 'Create Account' : 'Sign In'),
            ),
            SizedBox(height: isCompact ? 16 : 22),
            const Divider(),
            SizedBox(height: isCompact ? 12 : 16),
            _ServerConnectionSection(
              controller: _serverUrlController,
              testingConnection: _viewModel.testingConnection,
              healthStatus: _viewModel.healthStatus,
              connectionError: _viewModel.connectionError,
              onTestConnection: () =>
                  _viewModel.testConnection(_serverUrlController.text),
            ),
            if (isCompact) ...[
              const SizedBox(height: 16),
              const _CompactCapabilityStrip(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPasswordField({required bool isRegister}) {
    final obscure = _viewModel.obscurePassword;
    return TextFormField(
      key: const Key('auth_password_field'),
      controller: _passwordController,
      obscureText: obscure,
      autofillHints: isRegister
          ? const [AutofillHints.newPassword]
          : const [AutofillHints.password],
      onFieldSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: 'Password',
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        suffixIcon: IconButton(
          tooltip: obscure ? 'Show password' : 'Hide password',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
          onPressed: _viewModel.toggleObscurePassword,
        ),
      ),
      validator: _viewModel.validatePassword,
    );
  }
}

class _AuthHeroShowcase extends StatelessWidget {
  const _AuthHeroShowcase();

  static const Color _cardSurface = Color(0xFF042F2E);
  static const Color _cardBorder = Color(0xFF115E59);
  static const Color _iconTileBg = Color(0xFF0B463F);
  static const Color _accentMint = Color(0xFF5EEAD4);
  static const Color _subtitleMint = Color(0xFFCCFBF1);
  static const Color _leadText = Color(0xFFF0FDFA);

  static const List<(IconData, String, String)> _features = [
    (
      Icons.translate_rounded,
      'Tunisian Derja & Arabizi',
      'Native dialect & Latin-script Arabic clinical interpreter',
    ),
    (
      Icons.bolt_rounded,
      'Real-Time SSE Triage',
      'Live multi-turn differential diagnosis & 0–10 pain scales',
    ),
    (
      Icons.graphic_eq_rounded,
      'Voice STT & Neural TTS',
      'Faster-Whisper speech recognition & ar-TN neural voices',
    ),
    (
      Icons.health_and_safety_rounded,
      'Medical Guardrails',
      'Strict clinical scope & SAMU 190 red-flag alerts',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: _cardSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: tokens.accentGlow, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: tokens.accentGlow.withValues(alpha: 0.32),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const ExcludeSemantics(
                      child: Icon(
                        Icons.monitor_heart_rounded,
                        color: _accentMint,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _cardSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _cardBorder),
                    ),
                    child: Text(
                      'TUNISIAN CLINICAL COPILOT',
                      style: textTheme.labelSmall?.copyWith(
                        color: _accentMint,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                'Clinical AI Triage & Multilingual Decision Support',
                style: textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  height: 1.22,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Built for Tunisian consultations across Derja, Arabizi, MSA, French, and English with live differential reasoning.',
                style: textTheme.bodyMedium?.copyWith(
                  color: _leadText,
                  height: 1.45,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Column(
            children: [
              for (var i = 0; i < _features.length; i++) ...[
                _HeroFeatureCard(
                  icon: _features[i].$1,
                  title: _features[i].$2,
                  description: _features[i].$3,
                ),
                if (i < _features.length - 1) const SizedBox(height: 10),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroFeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _HeroFeatureCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _AuthHeroShowcase._cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _AuthHeroShowcase._cardBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _AuthHeroShowcase._iconTileBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: _AuthHeroShowcase._accentMint, size: 19),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.labelLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: textTheme.bodySmall?.copyWith(
                    color: _AuthHeroShowcase._subtitleMint,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactCapabilityStrip extends StatelessWidget {
  const _CompactCapabilityStrip();

  static const List<(IconData, String)> _items = [
    (Icons.translate_rounded, 'Derja & Arabizi'),
    (Icons.bolt_rounded, 'SSE Triage'),
    (Icons.graphic_eq_rounded, 'Voice STT/TTS'),
    (Icons.health_and_safety_rounded, 'SAMU 190'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final textTheme = Theme.of(context).textTheme;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _items.map((item) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.subtleBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(item.$1, size: 14, color: scheme.primary),
              ),
              const SizedBox(width: 6),
              Text(
                item.$2,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _AuthCardHeader extends StatelessWidget {
  const _AuthCardHeader();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        const MediAssistBrandMark(size: 48, iconSize: 24),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'MediAssist',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Multilingual Derja • AR • FR • EN',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthErrorBanner extends StatelessWidget {
  final String message;

  const _AuthErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: scheme.onErrorContainer,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerConnectionSection extends StatelessWidget {
  final TextEditingController controller;
  final bool testingConnection;
  final HealthStatus? healthStatus;
  final String? connectionError;
  final VoidCallback onTestConnection;

  const _ServerConnectionSection({
    required this.controller,
    required this.testingConnection,
    required this.healthStatus,
    required this.connectionError,
    required this.onTestConnection,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.hub_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'Backend Server',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final urlField = _buildUrlField();
            final testButton = _buildTestButton();
            if (constraints.maxWidth < 360) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [urlField, const SizedBox(height: 10), testButton],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: urlField),
                const SizedBox(width: 10),
                testButton,
              ],
            );
          },
        ),
        if (healthStatus != null) ...[
          const SizedBox(height: 12),
          _HealthStatusCard(health: healthStatus!),
        ],
        if (connectionError != null && healthStatus == null) ...[
          const SizedBox(height: 12),
          _AuthErrorBanner(message: connectionError!),
        ],
      ],
    );
  }

  Widget _buildUrlField() {
    return TextFormField(
      key: const Key('server_url_field'),
      controller: controller,
      keyboardType: TextInputType.url,
      decoration: const InputDecoration(
        labelText: 'Server URL',
        hintText: 'http://localhost:8000',
        isDense: true,
        prefixIcon: Icon(Icons.dns_outlined),
      ),
    );
  }

  Widget _buildTestButton() {
    return OutlinedButton(
      key: const Key('test_connection_button'),
      onPressed: testingConnection ? null : onTestConnection,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      child: testingConnection
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Test Connection'),
    );
  }
}

class _HealthStatusCard extends StatelessWidget {
  final HealthStatus health;

  const _HealthStatusCard({required this.health});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final bgColor = health.ok
        ? tokens.successContainer
        : scheme.tertiaryContainer;
    final fgColor = health.ok
        ? tokens.onSuccessContainer
        : scheme.onTertiaryContainer;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.subtleBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  health.ok
                      ? Icons.check_circle_rounded
                      : Icons.warning_amber_rounded,
                  size: 18,
                  color: fgColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    health.ok
                        ? 'Backend reachable (mode: ${health.defaultTranslationMode})'
                        : 'Backend connected, model check incomplete',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: fgColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _StatusChip(
                  label: 'Diag (${health.diagModel})',
                  active: health.diagLoaded,
                ),
                _StatusChip(
                  label: 'Translator (${health.translatorModel})',
                  active: health.translatorLoaded,
                ),
              ],
            ),
            if (health.lmstudioModels.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Loaded LM Studio models: ${health.lmstudioModels.join(', ')}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: fgColor),
              ),
            ],
            if (health.error != null) ...[
              const SizedBox(height: 8),
              _AuthErrorBanner(message: health.error!),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final bool active;

  const _StatusChip({required this.label, required this.active});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    return Semantics(
      label: '$label: ${active ? "loaded" : "not loaded"}',
      excludeSemantics: true,
      child: Chip(
        backgroundColor: tokens.cardBackground,
        side: BorderSide(color: tokens.subtleBorder),
        avatar: Icon(
          active ? Icons.check_circle : Icons.cancel_outlined,
          size: 16,
          color: active ? scheme.primary : scheme.error,
        ),
        label: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
      ),
    );
  }
}
