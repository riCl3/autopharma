import 'package:flutter/material.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/features/inventory/domain/medicine_search.dart';

/// Fuzzy medicine picker: type to search (name/brand/generic/barcode/SKU),
/// tap a suggestion to select. Used by purchase entry and orders.
class MedicinePickerField extends StatefulWidget {
  const MedicinePickerField({
    super.key,
    required this.medicines,
    required this.onSelected,
    this.label = 'Medicine',
    this.initialMedicine,
  });

  final List<Medicine> medicines;
  final ValueChanged<Medicine> onSelected;
  final String label;
  final Medicine? initialMedicine;

  @override
  State<MedicinePickerField> createState() => _MedicinePickerFieldState();
}

class _MedicinePickerFieldState extends State<MedicinePickerField> {
  final _ctrl = TextEditingController();
  List<Medicine> _suggestions = const [];
  Medicine? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialMedicine;
    if (_selected != null) _ctrl.text = _selected!.name;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    setState(() {
      _selected = null;
      _suggestions = MedicineSearch.search(
        text,
        widget.medicines,
      ).take(6).toList();
    });
  }

  void _select(Medicine medicine) {
    setState(() {
      _selected = medicine;
      _ctrl.text = medicine.name;
      _suggestions = const [];
    });
    widget.onSelected(medicine);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _ctrl,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _selected != null
                ? const Icon(Icons.check_circle, color: Colors.green)
                : null,
          ),
          onChanged: _onChanged,
        ),
        if (_suggestions.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final medicine in _suggestions)
                  ListTile(
                    dense: true,
                    title: Text(medicine.name),
                    subtitle: Text(
                      [
                        if (medicine.brandName != null) medicine.brandName!,
                        if (medicine.barcode != null) medicine.barcode!,
                        'Stock ${medicine.stock}',
                      ].join(' · '),
                    ),
                    onTap: () => _select(medicine),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
