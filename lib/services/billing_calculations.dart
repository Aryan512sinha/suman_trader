const defaultPaymentMode = 'cash';

enum IncomePeriod { day, month, year }

class WholesalerTotals {
  const WholesalerTotals({required this.paid, required this.due});

  final double paid;
  final double due;
}

class IncomeTotals {
  const IncomeTotals({
    required this.online,
    required this.cash,
  });

  final double online;
  final double cash;

  double get total => online + cash;
}

WholesalerTotals calculateWholesalerTotals({
  double openingDue = 0,
  required Iterable<Map<String, Object?>> bills,
  required Iterable<Map<String, Object?>> payments,
}) {
  final activeBills = {
    for (final bill in bills)
      if (bill['deleted_at'] == null) bill['id']: bill
  };
  var paid = 0.0;
  var due = openingDue;
  for (final bill in activeBills.values) {
    due += (bill['total'] as num?)?.toDouble() ?? 0;
  }
  for (final payment in payments) {
    final billId = payment['bill_id'];
    if (payment['deleted_at'] != null ||
        (billId != null && !activeBills.containsKey(billId))) {
      continue;
    }
    final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
    paid += amount;
    due -= amount;
  }
  return WholesalerTotals(
      paid: paid, due: (due * 100).round().clamp(0, double.infinity) / 100);
}

bool isValidOpeningDue(double value) =>
    value.isFinite &&
    value >= 0 &&
    value <= 9999999999.99 &&
    (value * 100).round() / 100 == value;

bool isWholesalerOverdue({
  required int? expectedPayDate,
  required double due,
  DateTime? now,
}) {
  if (expectedPayDate == null || due <= 0) return false;
  final expected = DateTime.fromMillisecondsSinceEpoch(expectedPayDate);
  final today = now ?? DateTime.now();
  return DateTime(expected.year, expected.month, expected.day)
      .isBefore(DateTime(today.year, today.month, today.day));
}

IncomeTotals calculateIncomeTotals({
  required Iterable<Map<String, Object?>> payments,
  required DateTime selected,
  required IncomePeriod period,
}) {
  var online = 0.0;
  var cash = 0.0;
  for (final payment in payments) {
    final paidOn = payment['paid_on'] as int?;
    if (payment['deleted_at'] != null || paidOn == null) continue;
    final date = kolkataDate(DateTime.fromMillisecondsSinceEpoch(paidOn));
    if (!_matchesPeriod(date, selected, period)) continue;
    final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
    if (payment['mode'] == 'online') {
      online += amount;
    } else {
      cash += amount;
    }
  }
  return IncomeTotals(online: online, cash: cash);
}

const _kolkataOffset = Duration(hours: 5, minutes: 30);

// UTC holds the local calendar fields without applying the device's time zone.
DateTime kolkataDate(DateTime instant) => instant.toUtc().add(_kolkataOffset);

int kolkataMidnight(DateTime calendarDate) =>
    DateTime.utc(calendarDate.year, calendarDate.month, calendarDate.day)
        .subtract(_kolkataOffset)
        .millisecondsSinceEpoch;

bool _matchesPeriod(DateTime date, DateTime selected, IncomePeriod period) {
  if (date.year != selected.year) return false;
  if (period == IncomePeriod.year) return true;
  if (date.month != selected.month) return false;
  return period == IncomePeriod.month || date.day == selected.day;
}
