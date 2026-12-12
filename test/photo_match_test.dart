import 'package:bangle_stock/constants.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/services/photo_match_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
      'original photo ranker orders scores before limiting and preserves scores across types',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'photo_match_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
    final db = await DbHelper.instance.db;
    addTearDown(() async {
      await db.close();
      await databaseFactory.deleteDatabase(path);
    });

    const queryPhoto = 'assets/branding/logo.png';
    final embeddedPaths = <String>[];
    Future<List<double>> mockEmbed(String path) async {
      embeddedPaths.add(path);
      return [1, 0];
    }

    Future<int> insert(String type, double? x, {int sets = 1}) =>
        DbHelper.instance.insert(Bangle(
          imagePath: queryPhoto,
          type: type,
          color: 'Red',
          size: '2.4',
          description: '',
          sets: sets,
          imageEmbedding: x == null ? null : [x, 1],
        ));

    final samePhoto = await insert('Churi', null, sets: 0);
    final otherType = await insert('Pola', 2);
    final sameType = await insert('Churi', 1);
    for (var i = 0; i < 6; i++) {
      await insert('Pola', 1.8 - i / 10);
    }

    final query = await mockEmbed(queryPhoto);
    final session = PhotoMatchSession();
    final all = await rankStockMatches(query, kAllTypes,
        embedFile: mockEmbed, session: session);
    expect(all.matches, hasLength(8));
    expect(all.matches.first.bangle.id, samePhoto);
    expect(all.matches.first.score, greaterThanOrEqualTo(0.85));
    expect(all.matches.first.bangle.quantity, 0);
    expect(all.matches[1].bangle.id, otherType);
    for (var i = 1; i < all.matches.length; i++) {
      expect(
          all.matches[i - 1].score, greaterThanOrEqualTo(all.matches[i].score));
    }

    final churi = await rankStockMatches(query, 'Churi',
        embedFile: mockEmbed, session: session);
    expect(
        churi.matches.map((match) => match.bangle.id), [samePhoto, sameType]);
    expect(churi.matches.first.score, all.matches.first.score);
    expect(
        churi.matches.every((match) => match.bangle.type == 'Churi'), isTrue);
    expect(embeddedPaths, [queryPhoto, queryPhoto]);
  });
}
