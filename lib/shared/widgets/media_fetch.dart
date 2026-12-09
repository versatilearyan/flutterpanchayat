/// Downloads a picture or animation, trying again when the network blinks (a lost signal, a failed name lookup,
/// a timeout or a busy server): after 1, 3 and 6 seconds. A file that isn't there (4xx) is not asked for again.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:panchayat/core/config/config.dart';

Future<Uint8List> fetchMediaBytes(Dio dio, String url) async {
  // Mobile data drops big downloads (frames, entries) part-way now and then: try again, waiting longer each time
  const waits = [1, 2, 4, 8, 15];
  for (var attempt = 0;; attempt++) {
    try {
      final r = await dio.get<List<int>>(mediaFetchUrl(url));
      final b = Uint8List.fromList(r.data ?? const []);
      if (b.isEmpty) throw StateError('Empty file: $url');
      return b;
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      final temporary = e.type != DioExceptionType.badResponse || status >= 500 || status == 429;
      if (!temporary || attempt >= waits.length) rethrow;
      await Future<void>.delayed(Duration(seconds: waits[attempt]));
    }
  }
}
