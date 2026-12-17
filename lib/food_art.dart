// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

const ink = Color(0xff141412);
const surface = Color(0xff20201e);
const raised = Color(0xff282824);
const stroke = Color(0xff3d3a33);
const amber = Color(0xffffb74e);
const ivory = Color(0xfff6efe3);
const muted = Color(0xffc7baaa);

const homeIllustrationAsset = 'assets/photos/home/stasya-cooking.png';

/// The approved artwork fills the cover; type stays editable and accessible.
class HomePortrait extends StatelessWidget {
  const HomePortrait({super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 600;
        return Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xff211d18))),
            Positioned.fill(
              child: Image.asset(
                homeIllustrationAsset,
                fit: BoxFit.cover,
                alignment: const Alignment(0.35, -0.35),
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const Center(
                  child: Icon(Icons.restaurant_menu, color: muted, size: 44),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xa41b1613),
                      Color(0x301b1613),
                      Color(0x001b1613),
                    ],
                    stops: [0, .35, .63],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x0015110f),
                      Color(0x0015110f),
                      Color(0x9915110f),
                    ],
                    stops: [0, .62, 1],
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: wide ? 257 : 220),
              child: SizedBox(
                width: box.maxWidth,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(wide ? 34 : 18, 30, 0, 22),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: SizedBox(
                      width: box.maxWidth * (wide ? .53 : .55),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(width: 26, height: 2, color: amber),
                          const SizedBox(height: 9),
                          Semantics(
                            header: true,
                            label: 'Стася готовит',
                            child: ExcludeSemantics(
                              child: Text(
                                'Стася\nготовит',
                                style: TextStyle(
                                  color: ivory,
                                  fontSize: wide ? 50 : 35,
                                  height: 1.02,
                                  letterSpacing: -.8,
                                  fontFamily: 'Georgia',
                                  fontFamilyFallback: const [
                                    'Times New Roman',
                                    'serif',
                                  ],
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Рецепты для дома',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xffe6d9c8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: const Color(0x73c1a68b)),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class FoodPhoto extends StatelessWidget {
  final String id;
  final bool ingredient, hero;
  final IconData fallback;
  const FoodPhoto(
    this.id, {
    super.key,
    this.ingredient = false,
    this.hero = false,
    this.fallback = Icons.restaurant,
  });
  @override
  Widget build(BuildContext context) {
    if (ingredient && id == 'neutral-ingredient') {
      return Center(child: Icon(fallback, size: 23, color: muted));
    }
    final path =
        'assets/photos/${ingredient ? "ingredients" : "dishes"}/$id.jpg';
    return Image.asset(
      path,
      key: ValueKey(path),
      width: double.infinity,
      height: double.infinity,
      excludeFromSemantics: true,
      gaplessPlayback: false,
      fit: hero ? BoxFit.contain : BoxFit.cover,
      errorBuilder: (_, _, _) => Center(
        child: Icon(fallback, size: hero ? 62 : 23, color: muted),
      ),
    );
  }
}

class DishHero extends StatelessWidget {
  final String dish, title, caption, eyebrow;
  const DishHero({
    super.key,
    required this.dish,
    required this.title,
    required this.caption,
    required this.eyebrow,
  });
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: stroke),
        color: const Color(0xff181816),
        borderRadius: BorderRadius.circular(26),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final height = box.maxWidth >= 630 ? 330.0 : 278.0;
          return SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.15,
                      center: Alignment(0.65, -0.5),
                      colors: [Color(0xff352a1e), Color(0xff171715)],
                    ),
                  ),
                ),
                Positioned(
                  right: box.maxWidth >= 630 ? 36 : 4,
                  top: -19,
                  width: box.maxWidth >= 630 ? 365 : box.maxWidth * 0.94,
                  height: height + 12,
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => const RadialGradient(
                      radius: 0.53,
                      colors: [Colors.white, Colors.white, Colors.transparent],
                      stops: [0, 0.65, 1],
                    ).createShader(r),
                    child: FoodPhoto(dish, hero: true),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x10141412),
                        Color(0x00141412),
                        Color(0xee141412),
                      ],
                      stops: [0, 0.45, 0.91],
                    ),
                  ),
                ),
                Positioned(
                  top: 19,
                  left: 19,
                  right: 19,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xe326211a),
                        border: Border.all(color: const Color(0xff68543a)),
                        borderRadius: BorderRadius.circular(40),
                      ),
                      child: Text(
                        eyebrow,
                        style: const TextStyle(
                          color: amber,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 17,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ivory,
                          fontSize: box.maxWidth >= 630 ? 39 : 30,
                          height: 1.03,
                          letterSpacing: -0.9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 13,
                          height: 1.22,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
