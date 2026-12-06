import 'package:flutter/material.dart';

class LikedArtwork extends StatelessWidget {
  final double size;
  const LikedArtwork({super.key, required this.size});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff4122be), Color(0xff8979d9), Color(0xffc6e8db)],
      ),
    ),
    child: Icon(Icons.favorite, color: Colors.white, size: size * .42),
  );
}
