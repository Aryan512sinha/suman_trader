import 'package:flutter/services.dart';

final phoneNumberFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.digitsOnly,
  LengthLimitingTextInputFormatter(10),
];

String? validateOptionalPhone(String? value) {
  final phone = value ?? '';
  return phone.isEmpty || RegExp(r'^[0-9]{10}$').hasMatch(phone)
      ? null
      : 'Enter a phone number with exactly 10 digits.';
}

void checkOptionalPhone(String? value) {
  final error = validateOptionalPhone(value);
  if (error != null) throw ArgumentError(error);
}
