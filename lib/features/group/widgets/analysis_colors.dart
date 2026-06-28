// lib/features/group/widgets/analysis_colors.dart
//
// Rainbow palette: red → orange → yellow → green → blue → purple
// Max 2 per hue family. Assigned by rank (0 = largest slice).

import 'package:flutter/material.dart';

const kRainbowColors = <Color>[
  Color(0xFFFF7A73), // rank 1 – coral red
  Color(0xFFFFB066), // rank 2 – soft orange
  Color(0xFFFFE654), // rank 5 – bright yellow
  Color(0xFFCEF5A6), // rank 6 – light lime green
  Color(0xFF70DC94), // rank 7 – pastel green
  Color(0xFF96D4FA), // rank 9 – light blue
  Color(0xFF6EADEE), // rank 10 – sky blue
  Color(0xFFABAEF6), // rank 11 – lavender blue
  Color(0xFFCEB1F8), // rank 12 – pastel purple
];

Color rankColor(int rank) {
  if (rank < 0 || rank >= kRainbowColors.length) return kRainbowColors.last;
  return kRainbowColors[rank];
}
