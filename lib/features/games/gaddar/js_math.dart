/// JavaScript Math behaviour for code ported from the web (Math.round rounds .5 up, min/max take several numbers).
library;

import 'dart:math' as math;

num jsMin(num a, num b, [num? c, num? d]) {
  var m = math.min(a, b);
  if (c != null) m = math.min(m, c);
  if (d != null) m = math.min(m, d);
  return m;
}

num jsMax(num a, num b, [num? c, num? d]) {
  var m = math.max(a, b);
  if (c != null) m = math.max(m, c);
  if (d != null) m = math.max(m, d);
  return m;
}

int jsRound(num v) => (v + .5).floor();
int jsFloor(num v) => v.floor();
int jsCeil(num v) => v.ceil();
num jsAbs(num v) => v.abs();
double jsSin(num v) => math.sin(v);
double jsCos(num v) => math.cos(v);
double jsSqrt(num v) => math.sqrt(v);
double jsAtan2(num y, num x) => math.atan2(y, x);
double jsHypot(num a, num b) => math.sqrt(a * a + b * b);
double jsPow(num a, num b) => math.pow(a, b).toDouble();

/// 32-bit integer multiply (Math.imul).
int jsImul(int a, int b) => ((a & 0xFFFFFFFF) * (b & 0xFFFFFFFF)).toSigned(32);
