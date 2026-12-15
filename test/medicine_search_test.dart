import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/widgets/qr_scanner_screen.dart';
import 'package:autopharma/features/inventory/domain/medicine_search.dart';

Medicine _med(
  String id,
  String name, {
  String? brand,
  String? generic,
  String? barcode,
  String? sku,
}) {
  final now = DateTime(2026);
  return Medicine(
    id: id,
    name: name,
    brandName: brand,
    genericName: generic,
    barcode: barcode,
    sku: sku,
    sellPriceCents: 100,
    stock: 5,
    minStockLevel: 1,
    gstRate: 12,
    prescriptionRequired: false,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  final medicines = [
    _med(
      '1',
      'Paracetamol',
      brand: 'Calpol',
      generic: 'Paracetamol',
      barcode: '8901234500017',
      sku: 'PAR',
    ),
    _med(
      '2',
      'Amoxicillin',
      brand: 'Mox',
      generic: 'Amoxicillin',
      barcode: '8901234500024',
      sku: 'AMX',
    ),
    _med(
      '3',
      'Metformin',
      brand: 'Glycomet',
      generic: 'Metformin hydrochloride',
      barcode: '8901234500048',
      sku: 'MET',
    ),
    _med(
      '4',
      'Omeprazole',
      brand: 'Omez',
      generic: 'Omeprazole',
      barcode: '8901234500055',
      sku: 'OMP',
    ),
  ];

  group('MedicineSearch', () {
    test('empty query returns all', () {
      expect(MedicineSearch.search('', medicines), medicines);
      expect(MedicineSearch.search('  ', medicines), medicines);
    });

    test('exact barcode ranks first (scan-to-cart path)', () {
      final results = MedicineSearch.search('8901234500024', medicines);
      expect(results.first.id, '2');
    });

    test('name prefix and substring rank above others', () {
      expect(MedicineSearch.search('para', medicines).first.id, '1');
      expect(MedicineSearch.search('cillin', medicines).first.id, '2');
    });

    test('brand and generic are searchable', () {
      expect(MedicineSearch.search('calpol', medicines).first.id, '1');
      expect(MedicineSearch.search('glycomet', medicines).first.id, '3');
      expect(MedicineSearch.search('hydrochloride', medicines).first.id, '3');
    });

    test('multi-token queries require every token to match', () {
      final results = MedicineSearch.search('metformin 500', medicines);
      // '500' appears nowhere; Metformin still matches on its token only if
      // every token matches — 500 does not, so result must be empty or
      // contain only medicines matching both tokens.
      expect(results.every((m) => m.id == '3'), isTrue);
      expect(MedicineSearch.search('para calpol', medicines).first.id, '1');
    });

    test('one-typo fuzzy token still finds the medicine', () {
      // 'paracetmol' (missing a) is edit-distance 1 from 'paracetamol'.
      final results = MedicineSearch.search('paracetmol', medicines);
      expect(results.first.id, '1');
    });

    test('fuzzywuzzy tolerates common misspellings', () {
      expect(MedicineSearch.search('amoxycilin', medicines).first.id, '2');
      expect(MedicineSearch.search('omperazole', medicines).first.id, '4');
      expect(MedicineSearch.search('metformn', medicines).first.id, '3');
      expect(MedicineSearch.search('calpl', medicines).first.id, '1');
      expect(MedicineSearch.search('paracitamol', medicines).first.id, '1');
    });

    test('no match returns empty', () {
      expect(MedicineSearch.search('zzzzqq', medicines), isEmpty);
    });
  });

  group('normalizeScannedCode', () {
    test('plain codes pass through trimmed', () {
      expect(normalizeScannedCode(' 8901234500017 '), '8901234500017');
    });

    test('URL payloads reduce to the last path segment', () {
      expect(
        normalizeScannedCode('https://pharmacy.example.com/m/8901234500017'),
        '8901234500017',
      );
    });
  });
}
