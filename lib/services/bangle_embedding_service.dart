import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

const int _imageSide = 224;
const int _embeddingSize = 256;
const String bangleModelAsset = 'assets/model/bangle_model.tflite';

class BangleEmbeddingService {
  BangleEmbeddingService._();

  static final BangleEmbeddingService instance = BangleEmbeddingService._();

  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;
  Future<void>? _initializing;
  Future<void> _inferenceQueue = Future<void>.value();

  Future<List<double>> embedFile(String path) async {
    final bytes = await File(path).readAsBytes();
    final pixels = await compute(_preprocessImage, bytes);
    final result = Completer<List<double>>();

    _inferenceQueue = _inferenceQueue.then((_) async {
      try {
        await _ensureInitialized();
        final input = pixels.reshape<double>([1, _imageSide, _imageSide, 3]);
        final output = <List<double>>[
          List<double>.filled(_embeddingSize, 0),
        ];
        await _isolateInterpreter!.run(input, output);
        result.complete(normalizeEmbedding(output.single));
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });

    return result.future;
  }

  Future<void> close() async {
    await _inferenceQueue;
    await _isolateInterpreter?.close();
    _isolateInterpreter = null;
    _interpreter?.close();
    _interpreter = null;
    _initializing = null;
  }

  Future<void> _ensureInitialized() async {
    if (_isolateInterpreter != null) return;
    final pending = _initializing ??= _initialize();
    try {
      await pending;
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    final options = InterpreterOptions()..threads = 2;
    late final Interpreter interpreter;
    try {
      interpreter = await Interpreter.fromAsset(
        bangleModelAsset,
        options: options,
      );
    } finally {
      options.delete();
    }

    final inputShape = interpreter.getInputTensors().single.shape;
    final outputShape = interpreter.getOutputTensors().single.shape;
    if (!listEquals(inputShape, const [1, _imageSide, _imageSide, 3]) ||
        !listEquals(outputShape, const [1, _embeddingSize])) {
      interpreter.close();
      throw StateError(
        'Unexpected bangle model tensors: input $inputShape, output $outputShape',
      );
    }

    try {
      _isolateInterpreter =
          await IsolateInterpreter.create(address: interpreter.address);
      _interpreter = interpreter;
    } catch (_) {
      interpreter.close();
      rethrow;
    }
  }
}

List<double> _preprocessImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Could not decode the bangle photo');
  }
  final oriented = img.bakeOrientation(decoded);
  final resized = img.copyResize(
    oriented,
    width: _imageSide,
    height: _imageSide,
    interpolation: img.Interpolation.linear,
  );
  final pixels = List<double>.filled(_imageSide * _imageSide * 3, 0);
  var offset = 0;
  for (var y = 0; y < _imageSide; y++) {
    for (var x = 0; x < _imageSide; x++) {
      final pixel = resized.getPixel(x, y);
      pixels[offset++] = pixel.r.toDouble();
      pixels[offset++] = pixel.g.toDouble();
      pixels[offset++] = pixel.b.toDouble();
    }
  }
  return pixels;
}

List<double> normalizeEmbedding(List<double> embedding) {
  if (embedding.length != _embeddingSize ||
      embedding.any((value) => !value.isFinite)) {
    throw const FormatException('Bangle model returned an invalid embedding');
  }
  final norm = math.sqrt(
    embedding.fold<double>(0, (sum, value) => sum + value * value),
  );
  if (norm <= 1e-12) {
    throw const FormatException('Bangle model returned an empty embedding');
  }
  return embedding.map((value) => value / norm).toList(growable: false);
}

double cosineSimilarity(List<double> left, List<double> right) {
  if (left.length != right.length || left.isEmpty) {
    throw ArgumentError('Embeddings must have the same non-zero length');
  }
  var dot = 0.0;
  var leftNorm = 0.0;
  var rightNorm = 0.0;
  for (var i = 0; i < left.length; i++) {
    final a = left[i];
    final b = right[i];
    if (!a.isFinite || !b.isFinite) {
      throw const FormatException('Embedding contains an invalid value');
    }
    dot += a * b;
    leftNorm += a * a;
    rightNorm += b * b;
  }
  if (leftNorm <= 1e-12 || rightNorm <= 1e-12) {
    throw const FormatException('Cannot compare an empty embedding');
  }
  return (dot / math.sqrt(leftNorm * rightNorm)).clamp(-1.0, 1.0);
}
