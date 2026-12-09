/// TEMPORARY diagnostic (2026-12-06): when a picture can't be painted because something above it has a broken
/// transform, print which part of the screen it is. Remove once found.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

int _reports = 0;

void probeBrokenPaint(FlutterErrorDetails d) {
  if (_reports >= 2 || kReleaseMode) return;
  final text = '${d.exception}';
  if (!text.contains('NaN') && !text.contains('Infinity')) return;
  _reports++;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    for (final view in RendererBinding.instance.renderViews) {
      _walk(view);
    }
  });
}

bool _bad(Matrix4 m) {
  for (final v in m.storage) {
    if (!v.isFinite) return true;
  }
  return m.determinant().abs() < 1e-9;
}

void _walk(RenderObject root) {
  void visit(RenderObject o) {
    if (o is RenderTransform) {
      final m = Matrix4.identity();
      if (o.child != null) o.applyPaintTransform(o.child!, m);
      if (_bad(m)) _report(o, 'RenderTransform matrix=${m.storage.map((v) => v.toStringAsFixed(2)).join(',')}');
    }
    if (o is RenderBox && o.hasSize && (!o.size.width.isFinite || !o.size.height.isFinite || o.size.width.isNaN)) {
      _report(o, 'bad size ${o.size}');
    }
    o.visitChildren(visit);
  }

  visit(root);
}

void _report(RenderObject o, String why) {
  final chain = <String>[];
  RenderObject? p = o;
  for (var i = 0; i < 40 && p != null; i++) {
    final extra = p is RenderBox && p.hasSize ? ' ${p.size.width.toStringAsFixed(0)}x${p.size.height.toStringAsFixed(0)}' : '';
    chain.add('${p.runtimeType}$extra');
    p = p.parent;
  }
  // Text below the broken part names it on screen
  final words = <String>[];
  void texts(RenderObject r) {
    if (words.length > 6) return;
    if (r is RenderParagraph) words.add(r.text.toPlainText());
    r.visitChildren(texts);
  }

  texts(o);
  debugPrint('PAINT-PROBE: $why\n  texts=$words\n  chain=${chain.join(' < ')}');
}
