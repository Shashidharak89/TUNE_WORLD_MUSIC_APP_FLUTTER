import 'package:flutter/material.dart';

class ArtworkSurface extends StatefulWidget {
  final Uri? uri;
  final Color fallback;
  final Color bottom;
  final Widget child;
  const ArtworkSurface({
    super.key,
    required this.uri,
    required this.child,
    this.fallback = const Color(0xff26372e),
    this.bottom = const Color(0xff151515),
  });
  @override
  State<ArtworkSurface> createState() => _ArtworkSurfaceState();
}

class _ArtworkSurfaceState extends State<ArtworkSurface> {
  static final colors = <Uri, Future<Color>>{};
  Future<Color>? color;
  void resolve() {
    final uri = widget.uri;
    if (uri == null) {
      color = null;
      return;
    }
    if (colors.length >= 48 && !colors.containsKey(uri))
      colors.remove(colors.keys.first);
    color = colors.putIfAbsent(uri, () async {
      try {
        final scheme = await ColorScheme.fromImageProvider(
          provider: NetworkImage(uri.toString()),
          brightness: Brightness.dark,
        );
        return Color.alphaBlend(Colors.black54, scheme.primary);
      } catch (_) {
        return const Color(0xff26372e);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    resolve();
  }

  @override
  void didUpdateWidget(ArtworkSurface old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri) resolve();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Color>(
    future: color,
    builder: (context, snapshot) => AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 400),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [snapshot.data ?? widget.fallback, widget.bottom],
        ),
      ),
      child: widget.child,
    ),
  );
}
