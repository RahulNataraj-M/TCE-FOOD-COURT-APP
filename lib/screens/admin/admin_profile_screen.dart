import 'package:material_ui/material_ui.dart';

import '../../controllers/cart_controller.dart';
import '../../repositories/app_settings_repository.dart';
import '../../services/app_scope.dart';
import '../../services/auth_service.dart';
import '../../services/firebase_errors.dart';
import '../../theme/app_theme.dart';

/// Admin profile screen: shows name, email, role badge and a sign-out button.
class AdminProfileScreen extends StatelessWidget {
  const AdminProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: Column(
        children: [
          Container(
            color: AppColors.surface,
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
            child: const Padding(
              padding: EdgeInsets.all(AppSpacing.marginMobile),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Admin Profile',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.marginMobile),
              children: [
                const _ReplacementFeeSettingsCard(),
                const SizedBox(height: AppSpacing.lg),
                _AdminCard(user: services.authService.currentUser),
                const SizedBox(height: AppSpacing.lg),
                _LogoutButton(authService: services.authService),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplacementFeeSettingsCard extends StatefulWidget {
  const _ReplacementFeeSettingsCard();

  @override
  State<_ReplacementFeeSettingsCard> createState() =>
      _ReplacementFeeSettingsCardState();
}

class _ReplacementFeeSettingsCardState
    extends State<_ReplacementFeeSettingsCard> {
  final TextEditingController _controller = TextEditingController();
  Stream<double>? _feePercentStream;
  double _currentPercent = AppSettingsRepository.defaultReplacementFeePercent;
  bool _isEditing = false;
  bool _isSaving = false;
  String? _inputError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _feePercentStream ??= AppScope.of(
      context,
    ).settingsRepository.watchReplacementFeePercent();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatPercent(double percent) {
    return percent == percent.roundToDouble()
        ? percent.toStringAsFixed(0)
        : percent.toString();
  }

  Future<void> _save() async {
    final percent = double.tryParse(_controller.text.trim());
    if (percent == null || !percent.isFinite || percent < 0 || percent > 100) {
      setState(() {
        _inputError = 'Enter a percentage from 0 to 100.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _inputError = null;
    });
    try {
      await AppScope.of(
        context,
      ).settingsRepository.setReplacementFeePercent(percent);
      if (!mounted) return;
      setState(() => _isEditing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Replacement fee updated to ${_formatPercent(percent)}%.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _inputError = FirebaseErrors.describe(error));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: _feePercentStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Replacement Fee',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(FirebaseErrors.describe(snapshot.error!)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _feePercentStream = AppScope.of(
                        context,
                      ).settingsRepository.watchReplacementFeePercent();
                    }),
                    child: const Text('Retry'),
                  ),
                ),
              ],
            ),
          );
        }
        if (!snapshot.hasData) {
          return const _SettingsCard(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: CircularProgressIndicator(),
              ),
            ),
          );
        }

        _currentPercent = snapshot.data!;
        if (!_isEditing) {
          final formatted = _formatPercent(_currentPercent);
          if (_controller.text != formatted) _controller.text = formatted;
        }

        return _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Replacement Fee',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onSurface,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              const Text(
                'Applied to the replacement item subtotal and rounded to the nearest rupee. A 0% rate disables the fee.',
                style: TextStyle(fontSize: 13, color: AppColors.secondary),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('replacement-fee-percent'),
                controller: _controller,
                enabled: _isEditing && !_isSaving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Fee percentage',
                  suffixText: '%',
                  errorText: _inputError,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerRight,
                child: _isEditing
                    ? Wrap(
                        spacing: AppSpacing.sm,
                        children: [
                          TextButton(
                            onPressed: _isSaving
                                ? null
                                : () => setState(() {
                                    _isEditing = false;
                                    _inputError = null;
                                    _controller.text = _formatPercent(
                                      _currentPercent,
                                    );
                                  }),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            key: const Key('save-replacement-fee'),
                            onPressed: _isSaving ? null : _save,
                            child: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Save Fee'),
                          ),
                        ],
                      )
                    : OutlinedButton(
                        key: const Key('edit-replacement-fee'),
                        onPressed: () => setState(() {
                          _isEditing = true;
                          _inputError = null;
                        }),
                        child: const Text('Edit Fee'),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: child,
    );
  }
}

class _AdminCard extends StatelessWidget {
  final dynamic user;

  const _AdminCard({this.user});

  @override
  Widget build(BuildContext context) {
    final name = user?.displayName?.trim();
    final email = user?.email;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 40,
            backgroundColor: AppColors.primary,
            child: Text(
              (name == null || name.isEmpty) ? 'A' : name[0].toUpperCase(),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: AppColors.onPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            (name == null || name.isEmpty) ? 'Administrator' : name,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            email ?? '',
            style: const TextStyle(fontSize: 14, color: AppColors.secondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: AppColors.primaryFixed,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Administrator',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LogoutButton extends StatelessWidget {
  final AuthService authService;

  const _LogoutButton({required this.authService});

  Future<void> _signOut(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await authService.signOut();
      CartController.instance.clear();
      navigator.popUntil((route) => route.isFirst);
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(FirebaseErrors.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: OutlinedButton(
        onPressed: () => _signOut(context),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.error,
          side: const BorderSide(color: AppColors.error, width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text(
          'Log Out',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}
