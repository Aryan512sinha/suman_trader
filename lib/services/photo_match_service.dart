import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/db_helper.dart';
import '../models/bangle.dart';
import '../sync/sync_service.dart';
import '../utils/stock_filters.dart';
import 'bangle_embedding_service.dart';

Future<({List<StockPhotoMatch> matches, int unavailable, Object? syncError})>
    rankStockMatches(
  List<double> query,
  String type, {
  String search = '',
  String color = 'All',
  String size = 'All',
  Future<List<double>> Function(String)? embedFile,
}) async {
  final embed = embedFile ?? BangleEmbeddingService.instance.embedFile;
  final candidates = filterBangles(await DbHelper.instance.getAll(),
      type: type, search: search, color: color, size: size);
  final ranked = <StockPhotoMatch>[];
  var unavailable = 0;
  var generatedEmbeddings = false;
  for (var bangle in candidates) {
    var embedding = bangle.imageEmbedding;
    if (embedding == null) {
      final withPhoto = await _ensureLocalPhoto(bangle);
      if (withPhoto == null) {
        unavailable++;
        continue;
      }
      bangle = withPhoto;
      embedding = await embed(bangle.imagePath);
      await DbHelper.instance.updateImageEmbedding(
        bangle.id!,
        embedding,
      );
      generatedEmbeddings = true;
      bangle = bangle.copyWith(imageEmbedding: embedding);
    }
    ranked.add((
      bangle: bangle,
      score: cosineSimilarity(query, embedding),
    ));
  }
  ranked.sort((left, right) => right.score.compareTo(left.score));
  final results = ranked.take(8).toList();
  final visible = <StockPhotoMatch>[];
  for (final result in results) {
    var bangle = result.bangle;
    final withPhoto = await _ensureLocalPhoto(bangle);
    if (withPhoto == null) {
      unavailable++;
    } else {
      bangle = withPhoto;
    }
    visible.add((bangle: bangle, score: result.score));
  }
  Object? syncError;
  if (generatedEmbeddings) {
    try {
      if (Supabase.instance.isInitialized &&
          Supabase.instance.client.auth.currentUser != null) {
        await SyncService.instance.push();
      }
    } catch (error) {
      syncError = error;
    }
  }
  return (matches: visible, unavailable: unavailable, syncError: syncError);
}

Future<Bangle?> _ensureLocalPhoto(Bangle bangle) async {
  final path = await resolveStockPhoto(bangle);
  return path == null ? null : bangle.copyWith(imagePath: path);
}

Future<String?> resolveStockPhoto(Bangle bangle) async {
  if (bangle.imagePath.isNotEmpty && await File(bangle.imagePath).exists()) {
    return bangle.imagePath;
  }
  final remotePath = bangle.imageRemotePath;
  if (remotePath == null || remotePath.isEmpty) return null;
  final localPath = await SyncService.instance.downloadPhoto(remotePath);
  if (localPath == null) return null;
  await DbHelper.instance.cacheDownloadedImage(
    id: bangle.id!,
    localPath: localPath,
    remotePath: remotePath,
  );
  return localPath;
}
