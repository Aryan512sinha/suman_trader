import 'package:bangle_stock/services/phone_number.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone entry filters non-digits and limits pasted numbers to 10 digits',
      () {
    const previous = TextEditingValue();
    var proposed = const TextEditingValue(text: '0abc123-456 78999');
    for (final formatter in phoneNumberFormatters) {
      proposed = formatter.formatEditUpdate(previous, proposed);
    }
    expect(proposed.text, '0123456789');
    expect(validateOptionalPhone(proposed.text), isNull);
  });

  test('only blank or exactly 10 ASCII digits can be saved', () {
    expect(validateOptionalPhone(''), isNull);
    expect(validateOptionalPhone('0123456789'), isNull);
    for (final invalid in [
      '123456789',
      '12345678901',
      '+919876543210',
      '12345abcde'
    ]) {
      expect(() => checkOptionalPhone(invalid), throwsArgumentError);
    }
  });
}
