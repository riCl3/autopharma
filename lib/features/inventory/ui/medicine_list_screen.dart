import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/utils/currency_utils.dart';
import 'package:autopharma/core/widgets/app_button.dart';
import 'package:autopharma/core/widgets/empty_state.dart';
import 'package:autopharma/core/widgets/status_pill.dart';
import 'package:autopharma/features/inventory/domain/medicine_filters.dart';
import 'package:autopharma/features/inventory/domain/medicine_notifier.dart';

/// Medicine master list: search, category/status filters and the full product
/// catalogue with pricing, tax and stock status.
class MedicineListScreen extends ConsumerStatefulWidget {
  const MedicineListScreen({super.key});

  @override
  ConsumerState<MedicineListScreen> createState() => _MedicineListScreenState();
}

class _MedicineListScreenState extends ConsumerState<MedicineListScreen> {
  final _searchCtrl = TextEditingController();
  MedicineStatusFilter _status = MedicineStatusFilter.all;
  String? _category;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final next = _searchCtrl.text;
    if (next == _query) return;
    setState(() => _query = next);
  }

  Future<void> _refresh() async {
    ref.invalidate(medicineNotifierProvider);
    await ref.read(medicineNotifierProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final asyncMedicines = ref.watch(medicineNotifierProvider);
    return asyncMedicines.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Text(
          'Could not load medicines: $error',
          style: TextStyle(color: context.tokens.textSecondary),
        ),
      ),
      data: _buildPage,
    );
  }

  Widget _buildPage(List<Medicine> medicines) {
    final tokens = context.tokens;
    final visible = filterMedicines(
      medicines,
      query: _query,
      category: _category,
      status: _status,
    );
    final lowStock = medicines
        .where((m) => m.isActive && m.stock <= m.minStockLevel)
        .length;

    return RefreshIndicator(
      onRefresh: _refresh,
      color: tokens.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          _buildHeader(medicines.length, lowStock),
          const SizedBox(height: 18),
          _buildToolbar(medicines),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              'Showing ${visible.length} of ${medicines.length} medicines',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tokens.textMuted,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: Icons.medication_outlined,
                title: 'No medicines found',
                subtitle:
                    'Adjust the search or filters, or add a new medicine.',
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return constraints.maxWidth >= 820
                    ? _buildTable(visible)
                    : _buildCards(visible);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(int total, int lowStock) {
    final tokens = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Medicine master',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                  letterSpacing: -0.5,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$total medicines · $lowStock need restocking · prices include GST',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        AppButton(
          text: 'Add medicine',
          icon: Icons.add,
          onPressed: () => context.push('/medicines/new'),
        ),
      ],
    );
  }

  Widget _buildToolbar(List<Medicine> medicines) {
    final tokens = context.tokens;
    final categories = medicineCategories(medicines);
    final category = categories.contains(_category) ? _category : null;

    final search = TextField(
      key: const ValueKey('medicine-search'),
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Search name, brand, generic, barcode…',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: _searchCtrl.clear,
              ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 620) {
                return Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 220,
                      child: _categoryDropdown(categories, category),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  search,
                  const SizedBox(height: 10),
                  _categoryDropdown(categories, category),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final filter in MedicineStatusFilter.values)
                _FilterPill(
                  key: ValueKey('medicine-filter-${filter.name}'),
                  label: filter.label,
                  selected: _status == filter,
                  onTap: () => setState(() => _status = filter),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoryDropdown(List<String> categories, String? selected) {
    return InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Category',
        prefixIcon: Icon(Icons.category_outlined, size: 20),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          key: const ValueKey('medicine-category'),
          isExpanded: true,
          isDense: true,
          value: selected,
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('All categories'),
            ),
            for (final category in categories)
              DropdownMenuItem<String?>(value: category, child: Text(category)),
          ],
          onChanged: (value) => setState(() => _category = value),
        ),
      ),
    );
  }

  Widget _buildTable(List<Medicine> medicines) {
    final tokens = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
        boxShadow: tokens.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: tokens.surfaceAlt.withValues(alpha: 0.6),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                _headerCell('MEDICINE', flex: 30),
                _headerCell('CATEGORY', flex: 13),
                _headerCell('PACK', flex: 13),
                _headerCell('GST', flex: 6),
                _headerCell('SELLING', flex: 12),
                _headerCell('STOCK', flex: 11),
                _headerCell('STATUS', flex: 12),
                const SizedBox(width: 36),
              ],
            ),
          ),
          for (var i = 0; i < medicines.length; i++) _buildRow(medicines[i], i),
        ],
      ),
    );
  }

  Widget _headerCell(String label, {required int flex}) {
    final tokens = context.tokens;
    return Expanded(
      flex: flex,
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: tokens.textMuted,
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _buildRow(Medicine medicine, int index) {
    final tokens = context.tokens;
    final low = medicine.isActive && medicine.stock <= medicine.minStockLevel;
    final identity = [
      if (medicine.brandName != null) medicine.brandName!,
      if (medicine.genericName != null) medicine.genericName!,
      if (medicine.strength != null) medicine.strength!,
    ].join(' · ');
    return Material(
      color: index.isEven
          ? tokens.surfaceAlt.withValues(alpha: 0.25)
          : Colors.transparent,
      child: InkWell(
        key: ValueKey('medicine-row-${medicine.id}'),
        onTap: () => context.push('/medicines/${medicine.id}/edit'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                flex: 30,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      medicine.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: medicine.isActive
                            ? tokens.textPrimary
                            : tokens.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      identity.isEmpty ? (medicine.sku ?? '—') : identity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(flex: 13, child: _mutedText(medicine.category ?? '—')),
              Expanded(flex: 13, child: _mutedText(_pack(medicine))),
              Expanded(flex: 6, child: _mutedText('${medicine.gstRate}%')),
              Expanded(
                flex: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      CurrencyUtils.format(medicine.sellPriceCents),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    if (medicine.mrpCents != null)
                      Text(
                        'MRP ${CurrencyUtils.format(medicine.mrpCents!)}',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 11,
                child: Text(
                  '${medicine.stock}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: low ? tokens.warning : tokens.textPrimary,
                  ),
                ),
              ),
              Expanded(
                flex: 12,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _statusPill(medicine),
                ),
              ),
              SizedBox(width: 36, child: _menu(medicine)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCards(List<Medicine> medicines) {
    final tokens = context.tokens;
    return Column(
      children: [
        for (final medicine in medicines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: ValueKey('medicine-row-${medicine.id}'),
                      onTap: () =>
                          context.push('/medicines/${medicine.id}/edit'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  medicine.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: medicine.isActive
                                        ? tokens.textPrimary
                                        : tokens.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _statusPill(medicine),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${medicine.category ?? 'Uncategorised'} · ${_pack(medicine)} · GST ${medicine.gstRate}%',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${CurrencyUtils.format(medicine.sellPriceCents)} · ${medicine.stock} in stock (min ${medicine.minStockLevel})',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _menu(medicine),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _pack(Medicine medicine) {
    final parts = [
      if (medicine.packSize != null) medicine.packSize!,
      if (medicine.saleUnit != null) medicine.saleUnit!,
    ];
    return parts.isEmpty ? '—' : parts.join(' · ');
  }

  Widget _mutedText(String value) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontFamily: 'Inter',
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      color: context.tokens.textSecondary,
    ),
  );

  Widget _statusPill(Medicine medicine) {
    final tokens = context.tokens;
    if (!medicine.isActive) {
      return StatusPill(label: 'Inactive', color: tokens.textMuted);
    }
    if (medicine.stock <= medicine.minStockLevel) {
      return StatusPill(label: 'Low stock', color: tokens.warning);
    }
    return StatusPill(label: 'Active', color: tokens.success);
  }

  Widget _menu(Medicine medicine) {
    return PopupMenuButton<String>(
      tooltip: 'Medicine actions',
      icon: Icon(
        Icons.more_horiz,
        size: 18,
        color: context.tokens.textSecondary,
      ),
      onSelected: (action) {
        switch (action) {
          case 'edit':
            context.push('/medicines/${medicine.id}/edit');
          case 'toggle':
            _toggleActive(medicine);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit details')),
        PopupMenuItem(
          value: 'toggle',
          child: Text(medicine.isActive ? 'Deactivate' : 'Reactivate'),
        ),
      ],
    );
  }

  Future<void> _toggleActive(Medicine medicine) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(medicineNotifierProvider.notifier);
    try {
      if (medicine.isActive) {
        await notifier.deactivate(medicine.id);
      } else {
        await notifier.reactivate(medicine.id);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            medicine.isActive
                ? '${medicine.name} deactivated'
                : '${medicine.name} reactivated',
          ),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not update: $error')),
      );
    }
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected
          ? tokens.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? tokens.primary.withValues(alpha: 0.45)
              : tokens.border,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? tokens.primary : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
