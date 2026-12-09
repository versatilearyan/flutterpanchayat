/// VIP and reward cosmetics: an animated frame round the avatar, a chat bubble, a room entry banner, a badge next to the
/// name and a profile page effect. Same rules as the web (lib/app/effects.ts, lib/app/vip-cosmetics.ts and
/// components/effects/VipFx.tsx):
///
/// - The files (links) always come from the server: `frameUrl`, `bubbleUrl`, `entryAnimationUrl`, `badgeUrl` and the
///   worn shop / CP rewards in `rewardEffects`. Nothing is invented.
/// - How each file is fitted (where the avatar sits in a frame, the text box inside a bubble, the name row on an entry
///   banner, the badge's band) comes from the bundled layout of the person's VIP level, [vipLayouts], or from the
///   reward's own fit set in the admin panel.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/core/theme/theme.dart';
import 'package:panchayat/shared/widgets/kit.dart';
import 'package:panchayat/shared/widgets/name_face.dart';
import 'package:panchayat/shared/widgets/net_image.dart';

/* ---------------- layouts (lib/app/effects.ts VIP_SETS) ---------------- */

/// A name plate drawn on a name frame (the wearer's name inside the frame's art).
class NamePlate {
  final String name;

  /// The plate's name font (Bag → Customize name & font), as in fonts.ts.
  final String? font;
  final double x, y, w, h; // percent of the frame picture
  final Color color, stroke;
  const NamePlate({required this.name, this.font, required this.x, required this.y, required this.w, required this.h, required this.color, required this.stroke});
}

/// How one set's files are fitted.
class FxLayout {
  /// Frame width ÷ avatar width, and where the avatar's centre sits in the frame (share of its height).
  final double frameScale, frameY;

  /// How big the frame is drawn round a seat / profile picture (frame width ÷ spot width); VIP frames use 1.45.
  final double? frameSize;

  /// The bubble art's inner text box: left, top, right, bottom as shares of the file.
  final List<double> bubbleBox;

  /// The entry banner's width ÷ height, the name row's left and right insets, and where the avatar starts (shares).
  final double entryRatio, entryLeft, entryRight, entryAvatarAt;
  final bool entryNoAvatar;

  /// The badge file's square canvas (px) and the band the art sits in (top, bottom px).
  final double badgeCanvas;
  final List<double> badgeBand;

  final NamePlate? plate;

  const FxLayout({
    required this.frameScale,
    required this.frameY,
    this.frameSize,
    required this.bubbleBox,
    required this.entryRatio,
    required this.entryLeft,
    required this.entryRight,
    required this.entryAvatarAt,
    this.entryNoAvatar = false,
    this.badgeCanvas = 320,
    required this.badgeBand,
    this.plate,
  });

  FxLayout copyWith({double? frameScale, double? frameY, double? frameSize, List<double>? bubbleBox, double? entryRatio, double? entryLeft, double? entryRight, double? entryAvatarAt, bool? entryNoAvatar, NamePlate? plate}) => FxLayout(
        frameScale: frameScale ?? this.frameScale,
        frameY: frameY ?? this.frameY,
        frameSize: frameSize ?? this.frameSize,
        bubbleBox: bubbleBox ?? this.bubbleBox,
        entryRatio: entryRatio ?? this.entryRatio,
        entryLeft: entryLeft ?? this.entryLeft,
        entryRight: entryRight ?? this.entryRight,
        entryAvatarAt: entryAvatarAt ?? this.entryAvatarAt,
        entryNoAvatar: entryNoAvatar ?? this.entryNoAvatar,
        badgeCanvas: badgeCanvas,
        badgeBand: badgeBand,
        plate: plate ?? this.plate,
      );
}

const _bubbleA = [0.12, 0.21, 0.89, 0.8];
const _bubbleB = [0.12, 0.22, 0.88, 0.79];
const _bubbleC = [0.13, 0.22, 0.88, 0.79];
const _band7 = [79.0, 256.0];

FxLayout _small(double scale, double y, List<double> bubble, List<double> band, {double canvas = 320}) => FxLayout(
      frameScale: scale,
      frameY: y,
      bubbleBox: bubble,
      entryRatio: 404 / 94,
      entryLeft: .14,
      entryRight: .09,
      entryAvatarAt: .125,
      badgeCanvas: canvas,
      badgeBand: band,
    );

FxLayout _wide(double scale, double y, List<double> bubble, List<double> band) => FxLayout(
      frameScale: scale,
      frameY: y,
      bubbleBox: bubble,
      entryRatio: 440 / 112,
      entryLeft: .13,
      entryRight: .08,
      entryAvatarAt: .11,
      badgeBand: band,
    );

/// VIP 1 to 11, in order.
final List<FxLayout> vipLayouts = [
  _small(1.25, .5, _bubbleA, const [69, 279]),
  _small(1.2, .52, _bubbleA, const [81, 283]),
  _small(1.3, .51, _bubbleA, const [89, 259]),
  _small(1.24, .52, _bubbleB, const [58, 176], canvas: 230),
  _wide(1.4, .47, _bubbleB, const [98, 242]),
  _wide(1.28, .52, _bubbleC, const [79, 255]),
  _wide(1.44, .47, _bubbleC, _band7),
  // VIP 8 to 11: no art bundled yet on the web either, so they use VIP 7's fit
  _wide(1.44, .47, _bubbleC, _band7),
  _wide(1.44, .47, _bubbleC, _band7),
  _wide(1.44, .47, _bubbleC, _band7),
  _wide(1.44, .47, _bubbleC, _band7),
];

/// The bundled layout for a VIP level (1 when none).
FxLayout layoutFor(int? level) => vipLayouts[((level ?? 1).clamp(1, 11)) - 1];

/* ---------------- the cosmetics one person wears ---------------- */

/// One worn file and how it's fitted.
class FxPiece {
  final String url;
  final FxLayout layout;
  const FxPiece(this.url, this.layout);
}

/// The badge: an SVGA plays; a picture shows still.
class FxBadge {
  final String url;
  final bool animated;
  final FxLayout layout;
  final int level;
  const FxBadge(this.url, {required this.animated, required this.layout, required this.level});
}

/// The page effect drawn across the top of someone's profile.
class FxPage {
  final String url;
  final double ratio; // width ÷ height
  const FxPage(this.url, this.ratio);
}

class VipFx {
  final FxPiece? frame, bubble, entry;
  final FxBadge? badge;
  final FxPage? page;

  /// The entry banner puts the picture and name into the animation's own slots (the Shop's setting): the image key
  /// for the picture, or "" to find it by name. Null: drawn over the banner.
  final String? entrySlot;
  const VipFx({this.frame, this.bubble, this.entry, this.badge, this.page, this.entrySlot});

  static const none = VipFx();
  bool get isEmpty => frame == null && bubble == null && entry == null && badge == null && page == null;

  /// Whether a link is an SVGA (Cloudinary keeps SVGA as "raw" uploads, often with no extension) or a picture.
  static bool isSvga(String url) {
    final path = url.split(RegExp(r'[?#]')).first.toLowerCase();
    if (RegExp(r'(\.svga|[_.-]svga)$').hasMatch(path)) return true;
    if (RegExp(r'\.(png|jpe?g|webp|gif|avif)$').hasMatch(path) || path.contains('/image/upload/')) return false;
    return true;
  }

  /// From a profile response (GET /users/me, /users/{id}/profile): `vipActive` false means no VIP cosmetics, but worn
  /// rewards still show. Null when the response doesn't say.
  static VipFx? fromProfile(Map<String, dynamic>? d) {
    if (d == null || d['vipActive'] is! bool) return null;
    if (d['vipActive'] != true) return _rewards(obj(d['rewardEffects']));
    return fromParticipant(d);
  }

  /// From a voice-room participant record (or an active VIP's profile).
  static VipFx fromParticipant(Map<String, dynamic> d) {
    final level = numOf(d['vipLevel'])?.toInt();
    final base = layoutFor(level);
    String? svga(String key) {
      final u = httpsUrl(d[key]);
      return u != null && isSvga(u) ? u : null;
    }

    final frame = level != null && level > 0 ? svga('frameUrl') : null;
    final bubble = svga('bubbleUrl');
    final entry = svga('entryAnimationUrl');
    final r = _rewards(obj(d['rewardEffects']));
    final badgeUrl = httpsUrl(d['badgeUrl']);
    final rawRewards = obj(d['rewardEffects']);
    final badge = r.badge ?? (badgeUrl != null && rawRewards?['BADGE'] == null ? FxBadge(badgeUrl, animated: isSvga(badgeUrl), layout: base, level: level ?? 0) : null);
    return VipFx(
      frame: r.frame ?? (frame != null ? FxPiece(frame, base) : null),
      bubble: r.bubble ?? (bubble != null ? FxPiece(bubble, base) : null),
      entry: r.entry ?? (entry != null ? FxPiece(entry, base) : null),
      entrySlot: r.entry != null ? r.entrySlot : null,
      badge: badge,
      page: r.page,
    );
  }

  /// Worn spend rewards (shop, CP Room Pass): each uses the fit of the VIP level the admin picked ("Fits like"),
  /// or its own fit when it brings one.
  static VipFx _rewards(Map<String, dynamic>? r) {
    if (r == null) return none;
    FxPiece? frame, bubble, entry;
    FxBadge? badge;
    FxPage? page;
    String? inSlot;
    ({String url, Map<String, dynamic> e, FxLayout layout})? slot(String k) {
      final e = obj(r[k]);
      final url = mediaSrc(e?['url']);
      if (e == null || url == null) return null;
      final lv = (numOf(e['layoutLevel']) ?? 1).toInt().clamp(1, 11);
      return (url: url, e: e, layout: _withFit(layoutFor(lv), obj(e['fit'])));
    }

    if (slot('FRAME') case final f?) {
      final nf = obj(f.e['nameFrame']);
      if (nf != null) {
        double n(String k, double d) => numOf(nf[k])?.toDouble() ?? d;
        frame = FxPiece(
          f.url,
          f.layout.copyWith(
            frameScale: n('scale', 1.4),
            frameY: n('y', .56),
            frameSize: n('size', 1.45),
            plate: NamePlate(
              name: str(nf['name']) ?? '',
              font: str(nf['font']),
              x: n('plateX', 21),
              y: n('plateY', 74),
              w: n('plateW', 58),
              h: n('plateH', 17),
              color: _hex(str(nf['color'])) ?? const Color(0xFFFFE9A8),
              stroke: _hex(str(nf['stroke'])) ?? const Color(0xFF0A2A80),
            ),
          ),
        );
      } else {
        frame = FxPiece(f.url, f.layout);
      }
    }
    if (slot('BUBBLE') case final b?) bubble = FxPiece(b.url, b.layout);
    if (slot('ENTRY') case final e?) {
      // The Shop's setting: the picture inside the animation's slot, over it, or none
      final raw = (str(e.e['avatar']) ?? '').trim();
      final a = raw.toUpperCase();
      inSlot = a == 'SLOT' ? '' : a.startsWith('SLOT:') ? raw.substring(5) : null;
      entry = FxPiece(e.url, a == 'NONE' ? e.layout.copyWith(entryNoAvatar: true) : e.layout);
    }
    if (slot('BADGE') case final b?) badge = FxBadge(b.url, animated: isSvga(b.url), layout: b.layout, level: 0);
    if (slot('PROFILE') case final p?) page = FxPage(p.url, _ratio(str(obj(p.e['fit'])?['pageRatio'])) ?? 1080 / 2340);
    return VipFx(frame: frame, bubble: bubble, entry: entry, badge: badge, page: page, entrySlot: inSlot);
  }

  /// A CP Room Pass reward's fit, for its preview; and its page effect's width ÷ height.
  static FxLayout withFit(FxLayout l, Map<String, dynamic>? f) => _withFit(l, f);
  static double pageRatio(Map<String, dynamic>? f) => _ratio(str(f?['pageRatio'])) ?? 1080 / 2340;

  /// A CP Room Pass reward's own fit, over the VIP layout it would use.
  static FxLayout _withFit(FxLayout l, Map<String, dynamic>? f) {
    if (f == null) return l;
    double? n(String k) => numOf(f[k])?.toDouble();
    final box = f['bubbleBox'] is List && (f['bubbleBox'] as List).length == 4 && (f['bubbleBox'] as List).every((v) => v is num) ? [for (final v in f['bubbleBox'] as List) (v as num).toDouble()] : null;
    final text = f['entryText'] is List && (f['entryText'] as List).length == 2 ? f['entryText'] as List : null;
    return l.copyWith(
      frameScale: (n('frameScale') ?? 0) > 0 ? n('frameScale') : null,
      frameY: n('frameY'),
      frameSize: (n('frameSize') ?? 0) > 0 ? n('frameSize') : null,
      bubbleBox: box,
      entryRatio: _ratio(str(f['entryRatio'])),
      entryLeft: text == null ? null : _pct(text[0]),
      entryRight: text == null ? null : _pct(text[1]),
      entryAvatarAt: _pct(f['entryAvatarAt']),
    );
  }
}

/// "404 / 94" → 4.29.
double? _ratio(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^\s*([\d.]+)\s*/\s*([\d.]+)\s*$').firstMatch(s);
  if (m == null) return double.tryParse(s.trim());
  final a = double.tryParse(m[1]!), b = double.tryParse(m[2]!);
  return a != null && b != null && b > 0 ? a / b : null;
}

/// "14%" → .14.
double? _pct(dynamic v) {
  if (v is num) return v > 1 ? v / 100 : v.toDouble();
  final s = str(v);
  if (s == null) return null;
  final n = double.tryParse(s.replaceAll('%', '').trim());
  return n == null ? null : n / 100;
}

Color? _hex(String? s) {
  if (s == null) return null;
  var h = s.replaceAll('#', '').trim();
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/* ---------------- widgets (components/effects/VipFx.tsx) ---------------- */

/// How a frame fits a spot of [box] px: the frame is drawn about 1.45× the spot, the avatar is sized to the frame's
/// window, and [drop] is the room to leave below for art that hangs lower.
///
/// [side] and [below]: how far the art reaches past the spot on each side, and under it.
({double avatar, double drop, double side, double below}) frameFit(FxLayout l, double box, [double kIn = 1.45]) {
  final k = _okScale(l.frameSize) ?? kIn;
  final scale = _okScale(l.frameScale) ?? 1.4;
  final y = l.frameY.isFinite ? l.frameY : .5;
  final w = box * k;
  return (
    avatar: (box * k / scale).roundToDouble(),
    drop: max(0, (w * (1 - y) - box / 2 - box * .12).roundToDouble()),
    side: max(0, ((w - box) / 2).roundToDouble()),
    below: max(0, (w * (1 - y) - box / 2).roundToDouble()),
  );
}

/// An avatar inside an animated frame. [size] is the avatar's own size; the frame is drawn bigger round it.
class VipFrame extends StatelessWidget {
  final FxPiece frame;
  final double size;
  final Widget child;
  const VipFrame({super.key, required this.frame, required this.size, required this.child});

  @override
  Widget build(BuildContext context) {
    final l = frame.layout;
    if (!size.isFinite || size <= 0) return child;
    final w = size * (_okScale(l.frameScale) ?? 1.4);
    final top = size / 2 - (l.frameY.isFinite ? l.frameY : .5) * w;
    final left = (size - w) / 2;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: child),
        Positioned(
          left: left,
          top: top,
          width: w,
          height: w,
          child: IgnorePointer(child: RepaintBoundary(child: MediaArt(url: frame.url, type: fxType(frame.url), size: w, quiet: true))),
        ),
        if (l.plate case final p?) Positioned(left: left, top: top, width: w, height: w, child: IgnorePointer(child: _Plate(plate: p, frameWidth: w))),
      ]),
    );
  }
}

class _Plate extends StatelessWidget {
  final NamePlate plate;
  final double frameWidth;
  const _Plate({required this.plate, required this.frameWidth});

  @override
  Widget build(BuildContext context) {
    final pw = frameWidth * plate.w / 100, ph = frameWidth * plate.h / 100;
    final name = plate.name.trim().isEmpty ? ' ' : plate.name.trim();
    final fs = max(6.0, min(ph * .62, pw / max(3, name.length) * 1.7));
    final style = nameFace(plate.font, display(fs, weight: FontWeight.w900, height: 1));
    return Stack(children: [
      Positioned(
        left: frameWidth * plate.x / 100,
        top: frameWidth * plate.y / 100,
        width: pw,
        height: ph,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Stack(children: [
              Text(name, maxLines: 1, style: style.copyWith(foreground: Paint()..style = PaintingStyle.stroke..strokeWidth = max(.5, fs * .08)..color = plate.stroke)),
              Text(name, maxLines: 1, style: style.copyWith(color: plate.color, shadows: [Shadow(color: plate.stroke, offset: Offset(0, max(1, fs * .06)))])),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// A spot of [size] px with an avatar, framed when the person wears a frame (the avatar shrinks into the frame's
/// window and the box keeps [size], so nothing around it moves). [avatar] draws the picture at a given size.
class VipAvatar extends StatelessWidget {
  final FxPiece? frame;
  final double size;
  final Widget Function(double size) avatar;

  /// Leave room below for frame art that hangs under the spot (seats).
  final bool keepDrop;
  const VipAvatar({super.key, required this.frame, required this.size, required this.avatar, this.keepDrop = false});

  @override
  Widget build(BuildContext context) {
    final f = frame;
    if (f == null) return avatar(size);
    final fit = frameFit(f.layout, size);
    return Padding(
      padding: EdgeInsets.only(bottom: keepDrop ? fit.drop : 0),
      // Most frames' window is a bit bigger than the spot: the photo must be allowed past it (a plain Center squeezed the
      // photo to the spot while the frame kept its full size, so frames sat off-centre and too big)
      child: SizedBox(
        width: size,
        height: size,
        child: OverflowBox(minWidth: 0, minHeight: 0, maxWidth: double.infinity, maxHeight: double.infinity, child: VipFrame(frame: f, size: fit.avatar, child: avatar(fit.avatar))),
      ),
    );
  }
}

/// The badge next to a name, [size] px tall (the art is about 1.5× as wide). The file is a square canvas with the art in
/// a band across the middle.
class VipBadge extends StatelessWidget {
  final FxBadge badge;
  final double size;
  const VipBadge({super.key, required this.badge, this.size = 18});

  @override
  Widget build(BuildContext context) {
    final l = badge.layout;
    final band = l.badgeBand[1] - l.badgeBand[0];
    // A broken band (from an admin fit) would make the art infinitely big: use the whole canvas instead
    final k = band.isFinite && band > 1 ? size / band : size / l.badgeCanvas;
    final canvas = l.badgeCanvas * k;
    final label = badge.level > 0 ? 'VIP ${badge.level}' : 'VIP';
    if (!badge.animated) {
      return Semantics(
        label: label,
        child: netImage(cacheWidth: 360, badge.url, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink(), gaplessPlayback: true),
      );
    }
    return Semantics(
      label: label,
      child: SizedBox(
        width: canvas,
        height: size,
        child: ClipRect(
          child: OverflowBox(
            maxWidth: canvas,
            maxHeight: canvas,
            alignment: Alignment.topLeft,
            child: Transform.translate(
              offset: Offset(0, -l.badgeBand[0] * k),
              child: IgnorePointer(child: RepaintBoundary(child: MediaArt(url: badge.url, type: fxType(badge.url), size: canvas, quiet: true))),
            ),
          ),
        ),
      ),
    );
  }
}

/// A box of text with the bubble art stretched behind it, the art's inner box over the text.
class VipBubble extends StatelessWidget {
  final FxPiece bubble;
  final Widget child;
  const VipBubble({super.key, required this.bubble, required this.child});

  @override
  Widget build(BuildContext context) {
    final b = safeBubbleBox(bubble.layout.bubbleBox);
    final bw = b[2] - b[0], bh = b[3] - b[1];
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        child: LayoutBuilder(builder: (context, k) {
          final w = k.maxWidth, h = k.maxHeight;
          if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) return const SizedBox.shrink();
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: -b[0] / bw * w,
              top: -b[1] / bh * h,
              width: w / bw,
              height: h / bh,
              child: IgnorePointer(child: RepaintBoundary(child: MediaArt(url: bubble.url, type: fxType(bubble.url), fit: BoxFit.fill, quiet: true))),
            ),
          ]);
        }),
      ),
      child,
    ]);
  }
}

/// The page effect across the top of a profile, as wide as the screen.
class VipPageEffect extends StatelessWidget {
  final FxPage page;
  const VipPageEffect({super.key, required this.page});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AspectRatio(aspectRatio: page.ratio, child: RepaintBoundary(child: MediaArt(url: page.url, type: fxType(page.url), fit: BoxFit.fill, quiet: true))),
      );
}

/// Someone's VIP effects from their profile, fetched once per app run and shared (chat list, DM header). The web reads
/// them from its people cache (VipBadgeFor in components/profile/IdTags.tsx).
final Map<String, Future<VipFx?>> _fxCache = {};

Future<VipFx?> personFx(String userId) => _fxCache.putIfAbsent(userId, () async {
      try {
        return VipFx.fromProfile(obj(await Api.instance.call('/api/v1/users/${Uri.encodeComponent(userId)}/profile', auth: true, forbiddenIsAccess: true)));
      } catch (_) {
        _fxCache.remove(userId);
        return null;
      }
    });

/// The VIP badge of [userId], once their profile says they have one; nothing otherwise.
class PersonVipBadge extends StatelessWidget {
  final String? userId;
  final double size;
  const PersonVipBadge({super.key, required this.userId, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final id = userId;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<VipFx?>(
      future: personFx(id),
      builder: (_, s) {
        final b = s.data?.badge;
        return b == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(left: 4), child: VipBadge(badge: b, size: size));
      },
    );
  }
}


/// How to play an effect file. Effect links are often Cloudinary "raw" SVGA uploads with no extension, which the
/// generic [mediaKind] guess would draw as a still picture: those play as SVGA (like the web's isSvga), MP4/SVG and
/// pictures are left to the guess.
String? fxType(String url) {
  final k = mediaKind(url);
  if (k == 'MP4' || k == 'SVG' || k == 'SVGA') return null;
  return VipFx.isSvga(url) ? 'SVGA' : null;
}

/// The bubble art's inner text box (left, top, right, bottom as shares of the file). An admin fit may give it in
/// percent or leave it empty; anything that isn't a real box falls back to the standard one, so a bubble never gets
/// an impossible size (the web's CSS quietly ignores those; Flutter can't paint them).
List<double> safeBubbleBox(List<double> b) {
  const standard = [0.12, 0.21, 0.89, 0.8];
  if (b.length != 4 || b.any((v) => !v.isFinite)) return standard;
  final v = b.any((x) => x > 1) ? [for (final x in b) x / 100] : b;
  if (v.any((x) => x < 0 || x > 1) || v[2] - v[0] < .1 || v[3] - v[1] < .1) return standard;
  return v;
}

/// A frame size or scale that can be drawn (a real number between 0.2 and 6), else null.
double? _okScale(double? v) => v != null && v.isFinite && v >= .2 && v <= 6 ? v : null;
