/// Name fonts people pick for their name (lib/app/fonts.ts).
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// A name in someone's chosen name font (lib/app/fonts.ts nameFace).
TextStyle nameFace(String? font, TextStyle base) => switch (font?.toLowerCase()) {
      'pacifico' => GoogleFonts.pacifico(textStyle: base),
      'dancing' => GoogleFonts.dancingScript(textStyle: base),
      'cinzel' => GoogleFonts.cinzelDecorative(textStyle: base),
      'yatra' => GoogleFonts.yatraOne(textStyle: base),
      'righteous' => GoogleFonts.righteous(textStyle: base),
      _ => base,
    };
