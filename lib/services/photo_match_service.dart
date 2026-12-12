import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/db_helper.dart';
import '../models/bangle.dart';
import '../sync/sync_service.dart';
import '../utils/stock_filters.dart';
import 'bangle_embedding_service.dart';

Future<
    ({
      List<StockPhotoMatch> matches,
      int unavailable,
      bool generatedEmbeddings
    })> rankStockMatches(
  List<double> query,
  String type, {
  String search = '',
  String color = 'All',
  String size = 'All',
  Future<List<double>> Function(String)? embedFile,
  PhotoMatchSession? session,
}) async {
  final embed = embedFile ?? BangleEmbeddingService.instance.embedFile;
  final candidates = filterBangles(
      await (session?.stock ?? DbHelper.instance.getAll()),
      type: type,
      search: search,
      color: color,
      size: size);
  final ranked = <StockPhotoMatch>[];
  var unavailable = 0;
  var generatedEmbeddings = false;
  for (var bangle in candidates) {
    final cached = session?.scores[bangle.id];
    if (cached != null) {
      ranked.add(cached);
      continue;
    }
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
    final match = (
      bangle: bangle,
      score: cosineSimilarity(query, embedding),
    );
    session?.scores[bangle.id!] = match;
    ranked.add(match);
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
    final match = (bangle: bangle, score: result.score);
    session?.scores[bangle.id!] = match;
    visible.add(match);
  }
  return (
    matches: visible,
    unavailable: unavailable,
    generatedEmbeddings: generatedEmbeddings
  );
}

/// A single query and stock snapshot. The filter bar discards it on retake or stock changes.
class PhotoMatchSession {
  final stock = DbHelper.instance.getAll();
  final scores = <int, StockPhotoMatch>{};
}

Future<void> syncGeneratedEmbeddings(void Function(String) onWarning) async {
  try {
    if (Supabase.instance.isInitialized &&
        Supabase.instance.client.auth.currentUser != null) {
      final result = await SyncService.instance.sync(waitForCurrent: true);
      if (!result.isOk || result.warnings.isNotEmpty) onWarning(result.message);
    }
  } catch (error) {
    onWarning('Cloud sync failed: $error');
  }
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
