import 'package:flutter/foundation.dart';

import '../constants.dart';
import '../models/bangle.dart';

class StockSummary {
  const StockSummary({
    required this.itemCount,
    required this.totalQuantity,
    required this.lowCount,
  });

  final int itemCount;
  final int totalQuantity;
  final int lowCount;
}

/// One in-memory copy of the stock list. Mutations replace only the changed row.
class StockStore {
  final ValueNotifier<List<Bangle>> items = ValueNotifier<List<Bangle>>([]);

  void replaceAll(List<Bangle> next) => items.value = next;

  void upsert(Bangle b) {
    final index = items.value.indexWhere((x) => x.id == b.id);
    if (index < 0) {
      items.value = <Bangle>[b, ...items.value];
      return;
    }
    final next = List<Bangle>.from(items.value);
    next[index] = b;
    items.value = next;
  }

  void setStock(int id, {required int sets, required int boxes}) {
    final index = items.value.indexWhere((x) => x.id == id);
    if (index < 0) return;
    final current = items.value[index];
    if (current.sets == sets && current.boxes == boxes) return;
    final next = List<Bangle>.from(items.value);
    next[index] = current.copyWith(sets: sets, boxes: boxes);
    items.value = next;
  }

  void remove(int id) =>
      items.value = items.value.where((b) => b.id != id).toList();

  void dispose() => items.dispose();
}

/// Single pass so summary chips never scan the list three times.
StockSummary summarize(Iterable<Bangle> items) {
  var count = 0;
  var total = 0;
  var low = 0;
  for (final b in items) {
    count++;
    total += b.quantity;
    if (b.quantity > 0 && b.quantity <= kLowStockThreshold) low++;
  }
  return StockSummary(itemCount: count, totalQuantity: total, lowCount: low);
}
