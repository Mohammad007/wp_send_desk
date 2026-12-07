import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import 'settings_models.dart';

class EvolutionSetupScreen extends ConsumerStatefulWidget {
  const EvolutionSetupScreen({super.key});

  @override
  ConsumerState<EvolutionSetupScreen> createState() =>
      _EvolutionSetupScreenState();
}

class _EvolutionSetupScreenState extends ConsumerState<EvolutionSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _baseUrlController = TextEditingController();
  final _instanceController = TextEditingController();
  final _apiKeyController = TextEditingController();

  bool _obscureKey = true;
  bool _isFetchingInstances = false;
  bool _isVerifying = false;
  String? _errorMessage;
  List<EvolutionInstanceSummary> _instances = [];
  EvolutionConnectionResult? _verifiedResult;

  @override
  void initState() {
    super.initState();
    final current = ref.read(settingsControllerProvider).valueOrNull;
    _baseUrlController.text =
        current?.apiBaseUrl ?? AppSettingsState.defaultBaseUrl;
    _instanceController.text = current?.instanceName ?? '';
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _instanceController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _fetchInstances() async {
    if (_baseUrlController.text.trim().isEmpty ||
        _apiKeyController.text.trim().isEmpty) {
      setState(() {
        _errorMessage =
            'Enter API Base URL and API Key before loading instances.';
      });
      return;
    }

    setState(() {
      _isFetchingInstances = true;
      _errorMessage = null;
    });

    try {
      final list = await ref
          .read(settingsControllerProvider.notifier)
          .fetchInstances(
            baseUrl: _baseUrlController.text,
            apiKey: _apiKeyController.text,
          );
      if (!mounted) return;
      setState(() {
        _instances = list;
        if (list.isNotEmpty && _instanceController.text.trim().isEmpty) {
          _instanceController.text = list.first.instanceName;
        }
        if (list.isEmpty) {
          _errorMessage = 'No instances found on this Evolution API server.';
        }
      });
    } on EvolutionApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } finally {
      if (mounted) setState(() => _isFetchingInstances = false);
    }
  }

  Future<void> _verifyConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isVerifying = true;
      _errorMessage = null;
      _verifiedResult = null;
    });

    try {
      final result = await ref
          .read(settingsControllerProvider.notifier)
          .verifyAndSaveCredentials(
            baseUrl: _baseUrlController.text,
            instanceName: _instanceController.text,
            apiKey: _apiKeyController.text,
          );
      if (!mounted) return;
      setState(() => _verifiedResult = result);
    } on EvolutionApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Verification failed: $e');
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_verifiedResult != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connection Result')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                      color: AppColors.successBg,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      color: AppColors.successFg,
                      size: 36,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Connection Verified',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Your Evolution API instance is saved. API Key is stored in Android secure storage.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _ResultRow(
                          icon: Icons.dns_outlined,
                          label: 'Instance',
                          value: _verifiedResult!.instanceName,
                        ),
                        const Divider(height: 24),
                        _ResultRow(
                          icon: Icons.wifi_tethering_rounded,
                          label: 'State',
                          value: _verifiedResult!.state,
                        ),
                        const Divider(height: 24),
                        _ResultRow(
                          icon: Icons.link_rounded,
                          label: 'API Base URL',
                          value: _verifiedResult!.baseUrl,
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  child: const Text('Continue →'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Evolution API Setup')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enter your Evolution API Base URL, API Key, and Instance Name.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _baseUrlController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'API Base URL *',
                    hintText: 'https://your-evolution-server.up.railway.app',
                  ),
                  validator: (v) {
                    final s = v?.trim() ?? '';
                    if (s.isEmpty ||
                        (!s.startsWith('http://') &&
                            !s.startsWith('https://'))) {
                      return 'Enter a valid http:// or https:// URL';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _apiKeyController,
                  obscureText: _obscureKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'API Key *',
                    hintText: 'Paste Evolution API Key',
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(() => _obscureKey = !_obscureKey);
                      },
                      icon: Icon(
                        _obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'API Key is required'
                      : null,
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _instanceController,
                        decoration: const InputDecoration(
                          labelText: 'Instance Name *',
                          hintText: 'e.g. my_whatsapp_instance',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Instance Name is required'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: OutlinedButton(
                        onPressed: _isFetchingInstances
                            ? null
                            : _fetchInstances,
                        child: _isFetchingInstances
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Load'),
                      ),
                    ),
                  ],
                ),
                if (_instances.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue:
                        _instances.any(
                          (i) =>
                              i.instanceName == _instanceController.text.trim(),
                        )
                        ? _instanceController.text.trim()
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Detected Instances',
                    ),
                    items: _instances
                        .map(
                          (i) => DropdownMenuItem(
                            value: i.instanceName,
                            child: Text(
                              '${i.instanceName} (${i.connectionStatus})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _instanceController.text = v);
                      }
                    },
                  ),
                ],
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.errorBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.errorFg,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: AppColors.errorFg,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _isVerifying ? null : _verifyConnection,
                  icon: _isVerifying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.link_rounded),
                  label: Text(
                    _isVerifying ? 'Verifying...' : 'Verify connection',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Verification calls GET /instance/connectionState/{instance}. '
                  'No message is sent during verification.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
