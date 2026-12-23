import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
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

  Future<void> _scan() async {
    final code = await scanBarcodeCode(context, title: 'Scan medicine');
    if (!mounted || code == null) return;
    final medicine = widget.medicines
        .where((m) => m.barcode == code)
        .firstOrNull;
    if (medicine == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No medicine found for code $code')),
      );
      return;
    }
    _select(medicine);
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
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_selected != null)
                  const Icon(Icons.check_circle, color: Colors.green),
                IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  tooltip: 'Scan QR / barcode',
                  onPressed: _scan,
                ),
              ],
            ),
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
