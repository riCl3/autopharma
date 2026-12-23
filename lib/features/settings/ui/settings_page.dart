import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:autopharma/core/data/attachment_service.dart';
import 'package:autopharma/core/data/backup_service.dart';
import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/utils/date_utils.dart' as dates;
import 'package:autopharma/core/utils/gst_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/app_card.dart';
import 'package:autopharma/core/widgets/app_text_field.dart';
import 'package:autopharma/core/widgets/section_header.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/employees/domain/employee_roles.dart';
import 'package:autopharma/features/employees/ui/permission_guard.dart';
import 'package:autopharma/features/settings/data/settings_repository.dart';
import 'package:autopharma/features/settings/domain/settings_notifier.dart';

/// Store setup, invoice numbering, hardware, locale, and backup/restore (§13).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _formKey = GlobalKey<FormState>();

  final _storeNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  final _salePrefixCtrl = TextEditingController();
  final _purchasePrefixCtrl = TextEditingController();
  final _srPrefixCtrl = TextEditingController();
  final _prPrefixCtrl = TextEditingController();
  final _poPrefixCtrl = TextEditingController();
  final _rxPrefixCtrl = TextEditingController();
  final _maxDiscountCtrl = TextEditingController();
  final _overrideCodeCtrl = TextEditingController();
  final _printerNameCtrl = TextEditingController();
  final _planNameCtrl = TextEditingController();

  String? _logoPath;
  bool _gstEnabled = true;
  int _defaultGstRate = 12;
  String _invoiceFormat = InvoiceFormats.a4;
  bool _autoPrintReceipt = false;
  String _scannerMode = ScannerModes.camera;
  String _currencyCode = 'INR';
  String _languageCode = 'en';
  bool _autoBackupEnabled = true;
  int _autoBackupIntervalHours = 24;
  bool _requireLogin = false;
  int _expiryAlertDays = 30;
  int _subscriptionReminderDays = 14;
  DateTime? _subscriptionExpiresAt;

  bool _hydrated = false;
  bool _saving = false;
  bool _backupBusy = false;
  List<BackupFileInfo> _backups = const [];

  @override
  void initState() {
    super.initState();
    _loadBackups();
  }

  @override
  void dispose() {
    for (final c in [
      _storeNameCtrl,
      _phoneCtrl,
      _emailCtrl,
      _addressCtrl,
      _gstinCtrl,
      _footerCtrl,
      _salePrefixCtrl,
      _purchasePrefixCtrl,
      _srPrefixCtrl,
      _prPrefixCtrl,
      _poPrefixCtrl,
      _rxPrefixCtrl,
      _maxDiscountCtrl,
      _overrideCodeCtrl,
      _printerNameCtrl,
      _planNameCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _hydrate(StoreSetting s, {bool force = false}) {
    if (_hydrated && !force) return;
    _hydrated = true;
    _storeNameCtrl.text = s.storeName;
    _phoneCtrl.text = s.phone;
    _emailCtrl.text = s.email ?? '';
    _addressCtrl.text = s.address;
    _gstinCtrl.text = s.gstin;
    _logoPath = s.logoPath;
    _gstEnabled = s.gstEnabled;
    _defaultGstRate = GstUtils.isAllowedRate(s.defaultGstRate)
        ? s.defaultGstRate
        : 12;
    _invoiceFormat = InvoiceFormats.all.contains(s.invoiceFormat)
        ? s.invoiceFormat
        : InvoiceFormats.a4;
    _footerCtrl.text = s.invoiceFooter;
    _salePrefixCtrl.text = s.salePrefix;
    _purchasePrefixCtrl.text = s.purchasePrefix;
    _srPrefixCtrl.text = s.saleReturnPrefix;
    _prPrefixCtrl.text = s.purchaseReturnPrefix;
    _poPrefixCtrl.text = s.purchaseOrderPrefix;
    _rxPrefixCtrl.text = s.prescriptionPrefix;
    _maxDiscountCtrl.text = '${s.maxDiscountPercent}';
    _overrideCodeCtrl.text = s.managerOverrideCode;
    _autoPrintReceipt = s.autoPrintReceipt;
    _printerNameCtrl.text = s.printerName ?? '';
    _scannerMode = ScannerModes.all.contains(s.scannerMode)
        ? s.scannerMode
        : ScannerModes.camera;
    _currencyCode = s.currencyCode;
    _languageCode = AppLanguages.labels.containsKey(s.languageCode)
        ? s.languageCode
        : 'en';
    _autoBackupEnabled = s.autoBackupEnabled;
    _autoBackupIntervalHours = s.autoBackupIntervalHours;
    _requireLogin = s.requireLogin;
    _expiryAlertDays = s.expiryAlertDays;
    _planNameCtrl.text = s.subscriptionPlanName;
    _subscriptionExpiresAt = s.subscriptionExpiresAt;
    _subscriptionReminderDays = s.subscriptionReminderDays;
  }

  Future<void> _loadBackups() async {
    try {
      final files = await const BackupService().listBackups();
      if (mounted) setState(() => _backups = files);
    } catch (_) {
      // Ignore if documents directory is unavailable (e.g. headless tests).
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _save(StoreSetting current) async {
    if (!_formKey.currentState!.validate()) return;
    final maxDisc = int.tryParse(_maxDiscountCtrl.text.trim()) ?? 15;
    setState(() => _saving = true);
    try {
      final updated = current.copyWith(
        storeName: _storeNameCtrl.text,
        phone: _phoneCtrl.text,
        email: Value(
          _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        ),
        address: _addressCtrl.text,
        gstin: _gstinCtrl.text,
        logoPath: Value(_logoPath),
        gstEnabled: _gstEnabled,
        defaultGstRate: _defaultGstRate,
        invoiceFormat: _invoiceFormat,
        invoiceFooter: _footerCtrl.text,
        salePrefix: _salePrefixCtrl.text,
        purchasePrefix: _purchasePrefixCtrl.text,
        saleReturnPrefix: _srPrefixCtrl.text,
        purchaseReturnPrefix: _prPrefixCtrl.text,
        purchaseOrderPrefix: _poPrefixCtrl.text,
        prescriptionPrefix: _rxPrefixCtrl.text,
        maxDiscountPercent: maxDisc,
        managerOverrideCode: _overrideCodeCtrl.text,
        autoPrintReceipt: _autoPrintReceipt,
        printerName: Value(
          _printerNameCtrl.text.trim().isEmpty
              ? null
              : _printerNameCtrl.text.trim(),
        ),
        scannerMode: _scannerMode,
        currencyCode: _currencyCode,
        languageCode: _languageCode,
        autoBackupEnabled: _autoBackupEnabled,
        autoBackupIntervalHours: _autoBackupIntervalHours,
        requireLogin: _requireLogin,
        expiryAlertDays: _expiryAlertDays,
        subscriptionPlanName: _planNameCtrl.text.trim().isEmpty
            ? 'Standard'
            : _planNameCtrl.text.trim(),
        subscriptionExpiresAt: Value(_subscriptionExpiresAt),
        subscriptionReminderDays: _subscriptionReminderDays,
      );
      final saved = await ref
          .read(settingsNotifierProvider.notifier)
          .save(updated);
      if (mounted) {
        _hydrate(saved, force: true);
        _snack('Settings saved');
      }
    } on ValidationException catch (e) {
      _snack(e.message, error: true);
    } catch (e) {
      _snack('Could not save settings: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickLogo() async {
    const service = AttachmentService();
    String? source = await service.pickFilePath(
      filter: 'Images (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg',
      title: 'Select store logo',
    );
    if (source == null && mounted) {
      final ctrl = TextEditingController();
      source = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Store logo path'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Image path (PNG / JPG)',
              hintText: r'C:\path\to\logo.png',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
              child: const Text('Use logo'),
            ),
          ],
        ),
      );
    }
    if (source == null || source.trim().isEmpty || !mounted) return;
    try {
      final stored = await service.copyLogoAttachment(source);
      if (mounted) setState(() => _logoPath = stored);
    } catch (e) {
      _snack('Could not load logo: $e', error: true);
    }
  }

  Future<void> _createBackup() async {
    setState(() => _backupBusy = true);
    try {
      final file = await ref
          .read(settingsNotifierProvider.notifier)
          .createManualBackup();
      await _loadBackups();
      _snack('Backup saved to ${file.path}');
    } catch (e) {
      _snack('Backup failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _exportJson() async {
    setState(() => _backupBusy = true);
    try {
      final file = await ref
          .read(settingsNotifierProvider.notifier)
          .exportJson();
      await _loadBackups();
      _snack('JSON exported to ${file.path}');
    } catch (e) {
      _snack('JSON export failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _restoreFromPath(String path) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore database?'),
        content: Text(
          'Restoring from "${p.basename(path)}" replaces the current '
          'database. A safety pre-restore snapshot will be saved first.\n\n'
          'Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore now'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      await ref.read(settingsNotifierProvider.notifier).restoreBackup(path);
      final fresh = await ref.read(settingsNotifierProvider.future);
      if (mounted) {
        _hydrate(fresh, force: true);
        await _loadBackups();
        _snack('Database restored from ${p.basename(path)}');
      }
    } on ValidationException catch (e) {
      _snack(e.message, error: true);
    } catch (e) {
      _snack('Restore failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _pickAndRestore() async {
    String? path = await const BackupService().backupsDirectory().then((
      _,
    ) async {
      return AttachmentService().pickFilePath(
        filter: 'SQLite backups (*.db)|*.db|All files (*.*)|*.*',
        title: 'Select backup .db file',
      );
    });
    if (path == null && mounted) {
      final ctrl = TextEditingController();
      path = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore from backup path'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Backup .db file path',
              hintText: r'C:\path\to\autopharma_backup.db',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
              child: const Text('Validate & restore'),
            ),
          ],
        ),
      );
    }
    if (path != null && path.trim().isNotEmpty && mounted) {
      await _restoreFromPath(path.trim());
    }
  }

  Future<void> _showSequencesDialog() async {
    final notifier = ref.read(settingsNotifierProvider.notifier);
    final sequences = await notifier.getDocumentSequences();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _SequencesDialog(
        sequences: sequences,
        onUpdate: (seq, nextVal) async {
          await notifier.setSequenceLastIssued(
            docType: seq.docType,
            financialYear: seq.financialYear,
            lastIssuedNumber: nextVal,
            prefix: seq.prefix,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final asyncSettings = ref.watch(settingsNotifierProvider);

    return PermissionGuard(
      permission: AppPermission.manageSettings,
      featureName: 'Settings & Backup',
      child: asyncSettings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load settings: $e')),
      data: (settings) {
        _hydrate(settings);
        return Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Settings & Backup',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: tokens.textPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Store identity, GST & invoices, hardware, and data backups',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppButton(
                    text: _saving ? 'Saving…' : 'Save Settings',
                    icon: Icons.save_outlined,
                    onPressed: _saving ? null : () => _save(settings),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const AppSectionHeader(
                title: 'Store profile',
                subtitle: 'Printed on GST invoices and statements',
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    _twoCol([
                      AppTextField(
                        controller: _storeNameCtrl,
                        label: 'Store name *',
                        prefixIcon: Icons.storefront_outlined,
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Store name is required'
                            : null,
                      ),
                      AppTextField(
                        controller: _gstinCtrl,
                        label: 'GSTIN',
                        hint: '15-character GSTIN',
                        prefixIcon: Icons.receipt_long_outlined,
                      ),
                      AppTextField(
                        controller: _phoneCtrl,
                        label: 'Phone',
                        prefixIcon: Icons.phone_outlined,
                      ),
                      AppTextField(
                        controller: _emailCtrl,
                        label: 'Email',
                        prefixIcon: Icons.email_outlined,
                      ),
                    ]),
                    const SizedBox(height: 12),
                    AppTextField(
                      controller: _addressCtrl,
                      label: 'Store address',
                      prefixIcon: Icons.location_on_outlined,
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (_logoPath != null && File(_logoPath!).existsSync())
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(_logoPath!),
                                width: 44,
                                height: 44,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Store logo (optional)',
                            ),
                            child: Text(
                              _logoPath == null
                                  ? 'No logo uploaded'
                                  : p.basename(_logoPath!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _pickLogo,
                          icon: const Icon(Icons.image_outlined, size: 17),
                          label: Text(_logoPath == null ? 'Upload' : 'Change'),
                        ),
                        if (_logoPath != null)
                          IconButton(
                            tooltip: 'Remove logo',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _logoPath = null),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const AppSectionHeader(
                title: 'Tax, invoice format & numbering',
                subtitle: 'GST defaults, receipt layout, prefixes & discounts',
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _gstEnabled,
                      onChanged: (v) => setState(() => _gstEnabled = v),
                      title: const Text('Enable GST billing'),
                      subtitle: const Text(
                        'Show GST rate breakup and HSN codes on invoices',
                      ),
                    ),
                    const SizedBox(height: 10),
                    _twoCol([
                      DropdownButtonFormField<int>(
                        initialValue: _defaultGstRate,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Default GST rate',
                        ),
                        items: [
                          for (final r in GstUtils.allowedRates)
                            DropdownMenuItem(value: r, child: Text('$r%')),
                        ],
                        onChanged: (v) =>
                            setState(() => _defaultGstRate = v ?? 12),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _invoiceFormat,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Default invoice format',
                        ),
                        items: [
                          for (final f in InvoiceFormats.all)
                            DropdownMenuItem(
                              value: f,
                              child: Text(InvoiceFormats.label(f)),
                            ),
                        ],
                        onChanged: (v) => setState(
                          () => _invoiceFormat = v ?? InvoiceFormats.a4,
                        ),
                      ),
                      AppTextField(
                        controller: _maxDiscountCtrl,
                        label: 'Max discount % without override',
                        keyboardType: TextInputType.number,
                      ),
                      AppTextField(
                        controller: _overrideCodeCtrl,
                        label: 'Manager override code',
                        obscureText: true,
                      ),
                    ]),
                    const SizedBox(height: 12),
                    AppTextField(
                      controller: _footerCtrl,
                      label: 'Invoice footer message',
                    ),
                    const SizedBox(height: 14),
                    _twoCol([
                      AppTextField(
                        controller: _salePrefixCtrl,
                        label: 'Sale invoice prefix',
                      ),
                      AppTextField(
                        controller: _purchasePrefixCtrl,
                        label: 'Purchase prefix',
                      ),
                      AppTextField(
                        controller: _srPrefixCtrl,
                        label: 'Sale return prefix',
                      ),
                      AppTextField(
                        controller: _prPrefixCtrl,
                        label: 'Purchase return prefix',
                      ),
                      AppTextField(
                        controller: _poPrefixCtrl,
                        label: 'Purchase order prefix',
                      ),
                      AppTextField(
                        controller: _rxPrefixCtrl,
                        label: 'Prescription prefix',
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _showSequencesDialog,
                        icon: const Icon(Icons.tag, size: 17),
                        label: const Text('View / adjust invoice sequences'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const AppSectionHeader(
                title: 'Printer, scanner & locale',
                subtitle: 'Hardware behavior, currency and language',
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _autoPrintReceipt,
                      onChanged: (v) => setState(() => _autoPrintReceipt = v),
                      title: const Text('Auto-print invoice on POS checkout'),
                    ),
                    const SizedBox(height: 10),
                    _twoCol([
                      AppTextField(
                        controller: _printerNameCtrl,
                        label: 'Default printer name (optional)',
                        hint: 'e.g. Epson TM-T82',
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _scannerMode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Barcode scanner mode',
                        ),
                        items: [
                          for (final m in ScannerModes.all)
                            DropdownMenuItem(
                              value: m,
                              child: Text(ScannerModes.label(m)),
                            ),
                        ],
                        onChanged: (v) => setState(
                          () => _scannerMode = v ?? ScannerModes.camera,
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _currencyCode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Currency',
                        ),
                        items: [
                          for (final c in CurrencyUtils.supported)
                            DropdownMenuItem(
                              value: c.code,
                              child: Text(c.label),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _currencyCode = v ?? 'INR'),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _languageCode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Language',
                        ),
                        items: [
                          for (final e in AppLanguages.labels.entries)
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _languageCode = v ?? 'en'),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const AppSectionHeader(
                title: 'Data safety — Backup & Restore',
                subtitle: 'Local SQLite snapshots and JSON export',
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _requireLogin,
                      onChanged: (v) => setState(() => _requireLogin = v),
                      title: const Text('Require user login on app startup'),
                      subtitle: const Text(
                        'Show the staff PIN sign-in screen when launching the app',
                      ),
                    ),
                    const Divider(height: 16),
                    _twoCol([
                      DropdownButtonFormField<int>(
                        initialValue: const [15, 30, 60, 90].contains(
                              _expiryAlertDays,
                            )
                            ? _expiryAlertDays
                            : 30,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Near-expiry alert window',
                        ),
                        items: const [
                          DropdownMenuItem(value: 15, child: Text('15 days before expiry')),
                          DropdownMenuItem(value: 30, child: Text('30 days before expiry')),
                          DropdownMenuItem(value: 60, child: Text('60 days before expiry')),
                          DropdownMenuItem(value: 90, child: Text('90 days before expiry')),
                        ],
                        onChanged: (v) =>
                            setState(() => _expiryAlertDays = v ?? 30),
                      ),
                      AppTextField(
                        controller: _planNameCtrl,
                        label: 'Subscription plan',
                      ),
                    ]),
                    const SizedBox(height: 10),
                    _twoCol([
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _subscriptionExpiresAt ??
                                      DateTime.now().add(
                                        const Duration(days: 30),
                                      ),
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime(2040),
                                );
                                if (picked != null && mounted) {
                                  setState(
                                    () => _subscriptionExpiresAt = picked,
                                  );
                                }
                              },
                              icon: const Icon(Icons.event_outlined, size: 17),
                              label: Text(
                                _subscriptionExpiresAt == null
                                    ? 'Set subscription renewal date'
                                    : 'Renews: ${dates.DateUtils.display(_subscriptionExpiresAt!)}',
                              ),
                            ),
                          ),
                          if (_subscriptionExpiresAt != null)
                            IconButton(
                              tooltip: 'Clear renewal date',
                              onPressed: () => setState(
                                () => _subscriptionExpiresAt = null,
                              ),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                        ],
                      ),
                      DropdownButtonFormField<int>(
                        initialValue: const [7, 14, 30].contains(
                              _subscriptionReminderDays,
                            )
                            ? _subscriptionReminderDays
                            : 14,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Subscription reminder window',
                        ),
                        items: const [
                          DropdownMenuItem(value: 7, child: Text('7 days before renewal')),
                          DropdownMenuItem(value: 14, child: Text('14 days before renewal')),
                          DropdownMenuItem(value: 30, child: Text('30 days before renewal')),
                        ],
                        onChanged: (v) =>
                            setState(() => _subscriptionReminderDays = v ?? 14),
                      ),
                    ]),
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: _autoBackupEnabled,
                            onChanged: (v) =>
                                setState(() => _autoBackupEnabled = v),
                            title: const Text('Automatic local backup'),
                            subtitle: Text(
                              settings.lastBackupAt == null
                                  ? 'No automatic or manual backup recorded yet'
                                  : 'Last backup: ${dates.DateUtils.displayTime(settings.lastBackupAt!)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        StatusPill(
                          label: switch (settings.lastBackupStatus) {
                            'ok' => 'Backup OK',
                            'failed' => 'Backup failed',
                            _ => 'Not backed up',
                          },
                          color: switch (settings.lastBackupStatus) {
                            'ok' => tokens.success,
                            'failed' => tokens.danger,
                            _ => tokens.warning,
                          },
                        ),
                      ],
                    ),
                    if (settings.lastBackupError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        settings.lastBackupError!,
                        style: TextStyle(fontSize: 12, color: tokens.danger),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 280,
                      child: DropdownButtonFormField<int>(
                        initialValue: const [6, 12, 24, 72, 168].contains(
                              _autoBackupIntervalHours,
                            )
                            ? _autoBackupIntervalHours
                            : 24,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Backup frequency',
                        ),
                        items: const [
                          DropdownMenuItem(value: 6, child: Text('Every 6 hours')),
                          DropdownMenuItem(
                            value: 12,
                            child: Text('Every 12 hours'),
                          ),
                          DropdownMenuItem(value: 24, child: Text('Daily (24h)')),
                          DropdownMenuItem(
                            value: 72,
                            child: Text('Every 3 days'),
                          ),
                          DropdownMenuItem(value: 168, child: Text('Weekly')),
                        ],
                        onChanged: (v) => setState(
                          () => _autoBackupIntervalHours = v ?? 24,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppButton(
                          text: _backupBusy ? 'Working…' : 'Backup Now (.db)',
                          icon: Icons.backup_outlined,
                          onPressed: _backupBusy ? null : _createBackup,
                        ),
                        AppButton(
                          text: 'Export JSON',
                          icon: Icons.data_object,
                          outlined: true,
                          onPressed: _backupBusy ? null : _exportJson,
                        ),
                        AppButton(
                          text: 'Restore from File…',
                          icon: Icons.restore_outlined,
                          outlined: true,
                          onPressed: _backupBusy ? null : _pickAndRestore,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Saved backups',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_backups.isEmpty)
                      Text(
                        'No backup files created yet.',
                        style: TextStyle(fontSize: 12.5, color: tokens.textMuted),
                      )
                    else
                      for (var i = 0; i < _backups.length; i++) ...[
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            _backups[i].isJson
                                ? Icons.code
                                : Icons.storage_outlined,
                          ),
                          title: Text(
                            _backups[i].name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${dates.DateUtils.displayTime(_backups[i].modifiedAt)} · '
                            '${(_backups[i].sizeBytes / 1024).toStringAsFixed(1)} KB',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_backups[i].isJson)
                                TextButton(
                                  onPressed: _backupBusy
                                      ? null
                                      : () => _restoreFromPath(_backups[i].path),
                                  child: const Text('Restore'),
                                ),
                              IconButton(
                                tooltip: 'Delete backup',
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: _backupBusy
                                    ? null
                                    : () async {
                                        await const BackupService().deleteBackup(
                                          _backups[i].path,
                                        );
                                        await _loadBackups();
                                      },
                              ),
                            ],
                          ),
                        ),
                        if (i != _backups.length - 1)
                          Divider(height: 1, color: tokens.border),
                      ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: AppButton(
                  text: _saving ? 'Saving…' : 'Save Settings',
                  icon: Icons.save_outlined,
                  onPressed: _saving ? null : () => _save(settings),
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
  }

  Widget _twoCol(List<Widget> children) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 680 ? 2 : 1;
        if (cols == 1) {
          return Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i != children.length - 1) const SizedBox(height: 12),
              ],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += 2) {
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: children[i]),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < children.length
                      ? children[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          );
          if (i + 2 < children.length) rows.add(const SizedBox(height: 12));
        }
        return Column(children: rows);
      },
    );
  }
}

class _SequencesDialog extends StatefulWidget {
  const _SequencesDialog({required this.sequences, required this.onUpdate});

  final List<DocumentSequence> sequences;
  final Future<void> Function(DocumentSequence seq, int lastIssued) onUpdate;

  @override
  State<_SequencesDialog> createState() => _SequencesDialogState();
}

class _SequencesDialogState extends State<_SequencesDialog> {
  late final Map<String, TextEditingController> _ctrls;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrls = {
      for (final s in widget.sequences)
        '${s.docType}|${s.financialYear}': TextEditingController(
          text: '${s.nextNumber}',
        ),
    };
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Document numbering sequences'),
      content: SizedBox(
        width: 460,
        child: widget.sequences.isEmpty
            ? const Text(
                'Sequences are created automatically when the first document '
                'of each type is issued.',
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final s in widget.sequences)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${s.docType} (${s.financialYear}) · ${s.prefix}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                controller:
                                    _ctrls['${s.docType}|${s.financialYear}'],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Last #',
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (widget.sequences.isNotEmpty)
          ElevatedButton(
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    final nav = Navigator.of(context);
                    for (final s in widget.sequences) {
                      final val = int.tryParse(
                        _ctrls['${s.docType}|${s.financialYear}']?.text
                                .trim() ??
                            '',
                      );
                      if (val != null && val >= 0 && val != s.nextNumber) {
                        await widget.onUpdate(s, val);
                      }
                    }
                    nav.pop();
                  },
            child: Text(_saving ? 'Saving…' : 'Save sequences'),
          ),
      ],
    );
  }
}
