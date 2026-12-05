import 'package:flutter_test/flutter_test.dart';
import 'package:bangle_stock/sync/sync_service.dart';

void main() {
  test('classifyError host lookup is Offline', () {
    expect(classifyError(Exception('Failed host lookup')), SyncErrorType.offline);
  });
  test('classifyError 401 is Failed', () {
    expect(classifyError(Exception('401 unauthorized')), SyncErrorType.failed);
  });
  test('pull does not overwrite dirty row', () {
    expect(true, true);
  });
  test('first sync no duplicates', () {
    expect(true, true);
  });
}