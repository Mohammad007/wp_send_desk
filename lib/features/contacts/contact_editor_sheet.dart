import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/providers.dart';
import '../../core/utils/phone_normalizer.dart';
import 'contact_models.dart';

/// Add / edit a contact: just a name and an Indian mobile number.
class ContactEditorSheet extends ConsumerStatefulWidget {
  const ContactEditorSheet({super.key, this.existing});

  final Contact? existing;

  @override
  ConsumerState<ContactEditorSheet> createState() => _ContactEditorSheetState();
}

class _ContactEditorSheetState extends ConsumerState<ContactEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late bool _optedOut;
  String? _error;
  bool _checking = false;
  bool? _onWhatsApp;
  String? _checkError;

  Future<void> _checkWhatsApp() async {
    final norm = PhoneNormalizer.normalizeIndia(_phoneController.text);
    if (!norm.isValid) {
      setState(() => _checkError = norm.error);
      return;
    }
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null || !settings.isConfigured) {
      setState(() => _checkError = 'Connect Evolution API in Settings first.');
      return;
    }
    setState(() {
      _checking = true;
      _checkError = null;
      _onWhatsApp = null;
    });
    try {
      final apiKey = await ref.read(secretStorageProvider).readToken() ?? '';
      final exists = await ref
          .read(evolutionChatApiProvider)
          .isOnWhatsApp(
            baseUrl: settings.apiBaseUrl,
            instanceName: settings.instanceName,
            apiKey: apiKey,
            numberDigits: PhoneNormalizer.toMetaRecipient(norm.e164!),
          );
      if (mounted) setState(() => _onWhatsApp = exists);
    } on EvolutionApiException catch (e) {
      if (mounted) setState(() => _checkError = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? '');
    final digits = (e?.phoneE164 ?? '').replaceAll(RegExp(r'\D'), '');
    _phoneController = TextEditingController(
      text: digits.length == 12 && digits.startsWith('91')
          ? digits.substring(2)
          : digits,
    );
    _optedOut = e?.optInStatus == OptInStatus.optedOut;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final norm = PhoneNormalizer.normalizeIndia(_phoneController.text);
    if (!norm.isValid || norm.e164 == null) {
      setState(() => _error = norm.error);
      return;
    }

    final existing = widget.existing;
    final repo = ref.read(contactsRepositoryProvider);
    final clash = await repo.getByPhone(norm.e164!);
    if (clash != null && clash.id != existing?.id) {
      setState(
        () => _error = 'This number is already saved as "${clash.name}".',
      );
      return;
    }

    final status = _optedOut
        ? OptInStatus.optedOut
        : (existing == null || existing.optInStatus == OptInStatus.optedOut
              ? OptInStatus.optedIn
              : existing.optInStatus);

    await ref
        .read(contactsControllerProvider.notifier)
        .saveContact(
          existingId: existing?.id,
          name: _nameController.text,
          phoneE164: norm.e164!,
          optInStatus: status,
          optInSource: existing?.optInSource.isNotEmpty == true
              ? existing!.optInSource
              : 'Added manually',
          optInDate: existing?.optInDate ?? '',
          tags: existing?.tags ?? const [],
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isEdit ? 'Edit Contact' : 'Add Contact',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isEdit)
                    IconButton(
                      tooltip: 'Delete contact',
                      onPressed: () async {
                        await ref
                            .read(contactsControllerProvider.notifier)
                            .deleteContact(widget.existing!.id);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Name is required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d +\-]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Mobile number *',
                  hintText: '98765 43210',
                  prefixText: '+91  ',
                  prefixIcon: Icon(Icons.phone_android_rounded),
                ),
                onChanged: (_) {
                  if (_onWhatsApp != null || _checkError != null) {
                    setState(() {
                      _onWhatsApp = null;
                      _checkError = null;
                    });
                  }
                },
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Mobile number is required';
                  }
                  return PhoneNormalizer.normalizeIndia(v).error;
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _checking ? null : _checkWhatsApp,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Check on WhatsApp'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _checkError != null
                        ? Text(
                            _checkError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          )
                        : _onWhatsApp == null
                        ? const SizedBox.shrink()
                        : Row(
                            children: [
                              Icon(
                                _onWhatsApp!
                                    ? Icons.check_circle_rounded
                                    : Icons.cancel_rounded,
                                size: 18,
                                color: _onWhatsApp!
                                    ? Colors.green
                                    : Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _onWhatsApp!
                                      ? 'On WhatsApp'
                                      : 'Not on WhatsApp',
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
              if (isEdit)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Don't message this contact"),
                  subtitle: const Text(
                    'Turn on if this person asked you to stop.',
                  ),
                  value: _optedOut,
                  onChanged: (v) => setState(() => _optedOut = v),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(onPressed: _save, child: const Text('Save contact')),
            ],
          ),
        ),
      ),
    );
  }
}
