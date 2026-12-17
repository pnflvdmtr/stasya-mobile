// ignore_for_file: deprecated_member_use
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import 'food_art.dart';

const coverFlourAsset = 'assets/photos/home/stasya-flour-paper.png';

/// A separate transparent detail. Keeping it as a layer preserves the portrait
/// crop and the precise asset coordinates used by the existing motion.
class CoverFlourDetail extends StatelessWidget {
  const CoverFlourDetail({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AspectRatio(
      aspectRatio: 1,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, .783, .87],
        ).createShader(rect),
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            .85,
            0,
            0,
            0,
            0,
            0,
            .79,
            0,
            0,
            0,
            0,
            0,
            .74,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]),
          child: Image.asset(
            coverFlourAsset,
            key: const ValueKey('home-flour-paper'),
            excludeFromSemantics: true,
            fit: BoxFit.contain,
          ),
        ),
      ),
    ),
  );
}

/// The base photo remains a fixed layer. Movement is limited to the two
/// small pendants; portrait and kitchen have no global transform.
class LivingCoverPhoto extends StatefulWidget {
  const LivingCoverPhoto({
    super.key,
    required this.alignment,
    required this.active,
    this.provider = const AssetImage(homeIllustrationAsset),
  });

  final Alignment alignment;
  final bool active;
  final ImageProvider provider;

  @override
  State<LivingCoverPhoto> createState() => _LivingCoverPhotoState();
}

class _LivingCoverPhotoState extends State<LivingCoverPhoto>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _duration = Duration(seconds: 9);
  static const _paintFrames = 216;
  final _frame = ValueNotifier<double>(0);
  int _lastBucket = -1;
  late final _motion = AnimationController(vsync: this, duration: _duration)
    ..addListener(_renderTick);

  void _renderTick() {
    // A shorter frame queue is enough for the slow vignette, even on ProMotion.
    final bucket = (_motion.value * _paintFrames).floor();
    if (bucket == _lastBucket) return;
    _lastBucket = bucket;
    _frame.value = _motion.value;
  }

  ImageInfo? _info;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(_loaded, onError: (_, _) {});
  bool _reduce = false, _scheduled = false, _paint = false;
  bool _foreground = true, _routeEnabled = true;
  ScrollPosition? _scroll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    _routeEnabled = TickerMode.of(context);
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_scheduleSync);
      _scroll = position;
      _scroll?.addListener(_scheduleSync);
    }
    _resolve();
    _scheduleSync();
  }

  void _resolve() {
    final stream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (_stream?.key == stream.key) return;
    _stream?.removeListener(_listener);
    _info?.dispose();
    _info = null;
    _stream = stream;
    _stream?.addListener(_listener);
  }

  void _loaded(ImageInfo info, bool sync) {
    if (!mounted) {
      info.dispose();
      return;
    }
    _info?.dispose();
    _info = info;
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant LivingCoverPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.provider != oldWidget.provider) _resolve();
    _scheduleSync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      // Paused apps may not receive another frame to run a post-frame callback.
      _motion.stop();
      if (_paint && mounted) setState(() => _paint = false);
      return;
    }
    _scheduleSync();
  }

  bool _coverOnScreen() {
    final position = _scroll;
    if (position == null) return true;
    final render = context.findRenderObject();
    if (render is! RenderBox ||
        !render.attached ||
        !render.hasSize ||
        !position.hasPixels ||
        !position.hasViewportDimension) {
      return false;
    }
    final viewport = RenderAbstractViewport.maybeOf(render);
    if (viewport == null) return true;
    final top = viewport.getOffsetToReveal(render, 0).offset;
    final pixels = position.pixels;
    // Allow only visible cover. Stop a little early once the small steam area
    // at the bottom is the only portion remaining on screen.
    return top + render.size.height > pixels + 4 &&
        top < pixels + position.viewportDimension;
  }

  void _scheduleSync() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final run =
          !_reduce &&
          widget.active &&
          _foreground &&
          _routeEnabled &&
          _info != null &&
          _coverOnScreen();
      if (run != _paint) setState(() => _paint = run);
      if (run && !_motion.isAnimating) {
        _motion.repeat();
      } else if (!run && _motion.isAnimating) {
        _motion.stop();
      }
    });
    binding.ensureVisualUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_scheduleSync);
    _motion.dispose();
    _frame.dispose();
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image(
          image: widget.provider,
          fit: BoxFit.cover,
          alignment: widget.alignment,
          excludeFromSemantics: true,
        ),
        if (_paint && _info != null)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('living-cover-effects'),
                painter: _CoverEarrings(_info!.image, widget.alignment, _frame),
              ),
            ),
          ),
      ],
    ),
  );
}

class _CoverEarrings extends CustomPainter {
  _CoverEarrings(this.photo, this.alignment, this.time) : super(repaint: time);
  final ui.Image photo;
  final Alignment alignment;
  final ValueListenable<double> time;

  // In master-image coordinates. Each cross-section hugs the chain/bead
  // with zero displacement on its perimeter. The upper hoop and skin are
  // intentionally outside of these regions.
  static const _left = <(double, double, double)>[
    (359, 927, 3),
    (366, 927, 5),
    (378, 927, 8),
    (386, 928, 16),
    (393, 928, 20),
    (402, 928, 21),
    (411, 928, 20),
    (417, 928, 15),
    (423, 928, 9),
    (426, 928, 4),
  ];
  static const _right = <(double, double, double)>[
    (326, 1132, 3),
    (335, 1132, 5),
    (350, 1132, 7),
    (362, 1133, 13),
    (370, 1133, 19),
    (379, 1134, 21),
    (390, 1134, 20),
    (396, 1134, 16),
    (402, 1134, 9),
    (405, 1134, 4),
  ];

  double _swing(double seconds, double delay, double radius) {
    final p = (seconds - delay) / 2.4;
    if (p <= 0 || p >= 1) return 0;
    return radius *
        math.sin(p * math.pi * 2.3) *
        math.pow(math.sin(math.pi * p), 1.25);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final seconds = time.value * 9;
    final left = _swing(seconds, .48, 7);
    final right = _swing(seconds, .71, 6.5);
    if (left.abs() < .08 && right.abs() < .08) return;
    final source = Size(photo.width.toDouble(), photo.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, source, size);
    final crop = alignment.inscribe(fit.source, Offset.zero & source);
    final frame = alignment.inscribe(fit.destination, Offset.zero & size);
    final shader = ui.ImageShader(
      photo,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
    );
    final paint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(frame.left, frame.top);
    canvas.scale(frame.width / crop.width, frame.height / crop.height);
    canvas.translate(-crop.left, -crop.top);
    if (left.abs() >= .08) _pendant(canvas, paint, _left, left, source);
    if (right.abs() >= .08) _pendant(canvas, paint, _right, right, source);
    canvas.restore();
  }

  void _pendant(
    Canvas canvas,
    Paint paint,
    List<(double, double, double)> shape,
    double move,
    Size size,
  ) {
    const xSamples = [-1.0, -.80, -.52, -.23, 0.0, .23, .52, .80, 1.0];
    final src = <Offset>[], dst = <Offset>[], indices = <int>[];
    final sx = size.width / 1536, sy = size.height / 1024;
    final top = shape.first.$1, bottom = shape.last.$1;
    for (var row = 0; row < shape.length; row++) {
      final (y, x, half) = shape[row];
      final distance = y - top;
      final taper =
          math.min(1.0, distance / 42) * math.min(1.0, (bottom - y) / 11);
      for (var col = 0; col < xSamples.length; col++) {
        final side = xSamples[col];
        final original = Offset((x + side * half) * sx, y * sy);
        final mask = (1.0 - side.abs()).clamp(0.0, .40) / .40;
        final dx = (move * taper).clamp(-half * .24, half * .24) * mask;
        final dy = -.15 * dx.abs() * taper;
        src.add(original);
        dst.add(original + Offset(dx * sx, dy * sy));
        if (row < shape.length - 1 && col < xSamples.length - 1) {
          final a = row * xSamples.length + col, b = a + xSamples.length;
          indices.addAll([a, a + 1, b, b, a + 1, b + 1]);
        }
      }
    }
    canvas.drawVertices(
      ui.Vertices(
        ui.VertexMode.triangles,
        dst,
        textureCoordinates: src,
        indices: indices,
      ),
      BlendMode.src,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CoverEarrings old) =>
      photo != old.photo || alignment != old.alignment || time != old.time;
}
