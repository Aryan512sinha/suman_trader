import 'package:flutter/widgets.dart';

void clearZeroAmount(TextEditingController controller) {
  if (double.tryParse(controller.text.trim()) == 0) controller.clear();
}

double? parseAmountOrZero(String text) =>
    text.trim().isEmpty ? 0 : double.tryParse(text.trim());
