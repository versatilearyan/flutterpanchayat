// A line-for-line port of the web's components/games/gaddar/looks.ts.
// ignore_for_file: curly_braces_in_flow_control_structures, constant_identifier_names, non_constant_identifier_names, slash_for_doc_comments, prefer_function_declarations_over_variables, prefer_const_declarations
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'package:panchayat/features/games/gaddar/canvas2d.dart';
import 'package:panchayat/features/games/gaddar/js_math.dart';

/**
 * How a villager can look: a topi/pagdi on the head, a kurta colour, and a little extra on the face.
 * Everything is drawn in code (no pictures to download), and the numbers are what the server remembers.
 */
const HATS = ["Pagdi", "Gandhi topi", "Cap", "Taaj", "Cowboy", "Chef topi", "Cone", "Patka", "Helmet", "Phool", "Party", "Kuch nahi"];
const SUITS = ["Mera rang", "Safed", "Kaala", "Laal", "Neela", "Hara", "Peela", "Gulabi", "Narangi", "Jamuni", "Sunehri", "Dhaari"];
const ACCS = ["Kuch nahi", "Chashma", "Moonchh", "Gamcha", "Tilak", "Daadhi", "Mask", "Bindi"];

const List<String?> SUIT_COLORS = [null, "#f5f1e8", "#2b2b33", "#d83a3a", "#2f6fd6", "#2e9a4f", "#f2c230", "#ef6fa8", "#f2873a", "#7a4fd0", "#d9a441", "#c0392b"];

typedef Look = ({int hat, int suit, int acc});
const Look DEFAULT_LOOK = (hat: 0, suit: 0, acc: 0);

const _key = "gaddar.look.v1";

/// The look you picked last time (kept on this phone, like the web's localStorage).
Future<Look> savedLook() async {
  try {
    final s = (await SharedPreferences.getInstance()).getString(_key);
    if (s != null) {
      final o = jsonDecode(s);
      int n(dynamic v) => v is num ? v.toInt() : 0;
      if (o is Map) return (hat: n(o["hat"]), suit: n(o["suit"]), acc: n(o["acc"]));
    }
  } catch (_) {
    // none saved
  }
  return DEFAULT_LOOK;
}

Future<void> saveLook(Look l) async {
  try {
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({"hat": l.hat, "suit": l.suit, "acc": l.acc}));
  } catch (_) {
    // ignore
  }
}

/** The hat, drawn with the head's centre at (0, -19). */
dynamic drawHat(Ctx2D ctx, num hat, String color) {
  ctx.lineWidth = 2.6;
  ctx.strokeStyle = "rgba(20,8,30,0.85)";
  ctx.lineJoin = "round";
  void stroke() {
    ctx.fill();
    ctx.stroke();
  }
  switch (hat) {
    case 0: // pagdi (turban)
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.ellipse(0, -31, 13.5, 7, 0, math.pi, 0);
      stroke();
      ctx.fillStyle = "rgba(255,255,255,0.5)";
      ctx.fillRect(-12, -32, 24, 3);
      break;
    case 1: // Gandhi topi
      ctx.fillStyle = "#f4f1e6";
      ctx.beginPath();
      ctx.moveTo(-13, -28);
      ctx.lineTo(-10, -38);
      ctx.lineTo(10, -38);
      ctx.lineTo(13, -28);
      ctx.closePath();
      stroke();
      break;
    case 2: // cap with a peak
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.ellipse(0, -30, 13, 8, 0, math.pi, 0);
      stroke();
      ctx.beginPath();
      ctx.ellipse(8, -29, 11, 3.5, 0, 0, math.pi * 2);
      stroke();
      break;
    case 3: // taaj (crown)
      ctx.fillStyle = "#ffd24a";
      ctx.beginPath();
      ctx.moveTo(-11, -29);
      ctx.lineTo(-12, -41);
      ctx.lineTo(-5, -35);
      ctx.lineTo(0, -43);
      ctx.lineTo(5, -35);
      ctx.lineTo(12, -41);
      ctx.lineTo(11, -29);
      ctx.closePath();
      stroke();
      ctx.fillStyle = "#e5484d";
      ctx.beginPath();
      ctx.arc(0, -34, 2, 0, math.pi * 2);
      ctx.fill();
      break;
    case 4: // cowboy
      ctx.fillStyle = "#8a5a2b";
      ctx.beginPath();
      ctx.ellipse(0, -29, 19, 5, 0, 0, math.pi * 2);
      stroke();
      ctx.beginPath();
      ctx.roundRect(-9, -42, 18, 15, 5);
      stroke();
      break;
    case 5: // chef topi
      ctx.fillStyle = "#fff";
      ctx.beginPath();
      ctx.arc(-6, -37, 6, 0, math.pi * 2);
      ctx.arc(6, -37, 6, 0, math.pi * 2);
      ctx.arc(0, -41, 7, 0, math.pi * 2);
      stroke();
      ctx.fillRect(-9, -36, 18, 9);
      ctx.strokeRect(-9, -36, 18, 9);
      break;
    case 6: // party cone
      ctx.fillStyle = "#ff5fa2";
      ctx.beginPath();
      ctx.moveTo(-9, -29);
      ctx.lineTo(0, -47);
      ctx.lineTo(9, -29);
      ctx.closePath();
      stroke();
      ctx.fillStyle = "#ffe14a";
      ctx.beginPath();
      ctx.arc(0, -47, 2.6, 0, math.pi * 2);
      ctx.fill();
      break;
    case 7: // patka (a plain cloth knot)
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.arc(0, -35, 6, 0, math.pi * 2);
      stroke();
      ctx.beginPath();
      ctx.ellipse(0, -30, 13.5, 5.5, 0, math.pi, 0);
      stroke();
      break;
    case 8: // helmet
      ctx.fillStyle = "#e0a93a";
      ctx.beginPath();
      ctx.ellipse(0, -30, 14, 10, 0, math.pi, 0);
      stroke();
      ctx.fillStyle = "rgba(255,255,255,0.4)";
      ctx.fillRect(-2, -40, 4, 10);
      break;
    case 9: // phool (a flower)
      ctx.fillStyle = "#ff7ab8";
      for (var i = 0; i < 5; i++) {
        final a = (i / 5) * math.pi * 2;
        ctx.beginPath();
        ctx.arc(6 + jsCos(a) * 4, -33 + jsSin(a) * 4, 3.2, 0, math.pi * 2);
        ctx.fill();
      }
      ctx.fillStyle = "#ffe14a";
      ctx.beginPath();
      ctx.arc(6, -33, 2.4, 0, math.pi * 2);
      ctx.fill();
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.ellipse(0, -30, 13, 5, 0, math.pi, 0);
      ctx.fill();
      break;
    case 10: // party cap with a pom-pom
      ctx.fillStyle = "#6c5ce7";
      ctx.beginPath();
      ctx.ellipse(0, -30, 13, 8, 0, math.pi, 0);
      stroke();
      ctx.fillStyle = "#fff";
      ctx.beginPath();
      ctx.arc(0, -40, 4, 0, math.pi * 2);
      stroke();
      break;
    default: // no hat
      break;
  }
}

/** The little extra on the face. */
dynamic drawAcc(Ctx2D ctx, num acc) {
  ctx.lineJoin = "round";
  switch (acc) {
    case 1: // glasses
      ctx.strokeStyle = "#111";
      ctx.lineWidth = 2;
      ctx.fillStyle = "rgba(120,200,255,0.45)";
      for (final x in [-6, 6]) {
        ctx.beginPath();
        ctx.arc(x, -20, 4.6, 0, math.pi * 2);
        ctx.fill();
        ctx.stroke();
      }
      ctx.beginPath();
      ctx.moveTo(-1.4, -20);
      ctx.lineTo(1.4, -20);
      ctx.stroke();
      break;
    case 2: // moonchh
      ctx.fillStyle = "#2a1a12";
      ctx.beginPath();
      ctx.moveTo(-8, -13);
      ctx.quadraticCurveTo(-4, -17, 0, -14);
      ctx.quadraticCurveTo(4, -17, 8, -13);
      ctx.quadraticCurveTo(4, -11, 0, -12.5);
      ctx.quadraticCurveTo(-4, -11, -8, -13);
      ctx.fill();
      break;
    case 3: // gamcha round the neck
      ctx.fillStyle = "#d83a3a";
      ctx.fillRect(-12, -8, 24, 6);
      ctx.fillStyle = "#fff";
      for (var x = -10; x < 10; x += 6) ctx.fillRect(x, -8, 2, 6);
      break;
    case 4: // tilak
      ctx.fillStyle = "#e5484d";
      ctx.fillRect(-1.5, -30, 3, 8);
      break;
    case 5: // daadhi
      ctx.fillStyle = "#e8e8e8";
      ctx.beginPath();
      ctx.moveTo(-11, -17);
      ctx.quadraticCurveTo(0, 4, 11, -17);
      ctx.quadraticCurveTo(0, -10, -11, -17);
      ctx.fill();
      break;
    case 6: // mask
      ctx.fillStyle = "#e7f0ff";
      ctx.beginPath();
      ctx.roundRect(-10, -17, 20, 9, 4);
      ctx.fill();
      ctx.strokeStyle = "rgba(20,8,30,0.6)";
      ctx.lineWidth = 1.6;
      ctx.stroke();
      break;
    case 7: // bindi
      ctx.fillStyle = "#e5484d";
      ctx.beginPath();
      ctx.arc(0, -27, 2.4, 0, math.pi * 2);
      ctx.fill();
      break;
    default:
      break;
  }
}
