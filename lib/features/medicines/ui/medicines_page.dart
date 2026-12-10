import 'package:flutter/material.dart';

import 'package:autopharma/core/widgets/coming_soon_page.dart';

/// Medicines module placeholder. Data wiring arrives in a later milestone.
class MedicinesPage extends StatelessWidget {
  const MedicinesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ComingSoonPage(
      title: 'Medicines',
      description: 'Medicine management is coming in a later milestone.',
    );
  }
}
