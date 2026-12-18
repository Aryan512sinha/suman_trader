import 'package:bangle_stock/services/wholesaler_reminders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('monthly dates clamp short months and return to the selected day', () {
    final anchor = DateTime.utc(2027, 1, 31, 9, 15);
    expect(collectionDate(anchor, CollectionFrequency.monthly, 1),
        DateTime.utc(2027, 2, 28, 9, 15));
    expect(collectionDate(anchor, CollectionFrequency.monthly, 2),
        DateTime.utc(2027, 3, 31, 9, 15));
  });

  test('yearly leap dates and weekly reminder times use the Kolkata calendar',
      () {
    expect(
        collectionDate(
            DateTime.utc(2028, 2, 29, 9), CollectionFrequency.yearly, 1),
        DateTime.utc(2029, 2, 28, 9));
    final date = collectionDate(
        DateTime.utc(2027, 1, 4, 9), CollectionFrequency.weekly, 1);
    expect(reminderTimestamp(date),
        DateTime.utc(2027, 1, 11, 3, 30).millisecondsSinceEpoch);
  });
}
