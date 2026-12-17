// ignore_for_file: deprecated_member_use
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:what_to_eat/living_cover.dart';

void main() {
  testWidgets('Анимация украшений работает только на видимой обложке', (
    tester,
  ) async {
    final provider = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 48, 32),
        Paint()..color = Colors.brown,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(48, 32);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      return MemoryImage(bytes);
    }))!;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final flags = ValueNotifier((active: true, reduce: false));
    addTearDown(flags.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            // Wait for the first raster in real time while widget tests use a fake clock.
            return ValueListenableBuilder(
              valueListenable: flags,
              builder: (context, state, _) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: state.reduce),
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      SizedBox(
                        width: 390,
                        height: 280,
                        child: LivingCoverPhoto(
                          provider: provider,
                          alignment: const Alignment(.64, -1),
                          active: state.active,
                        ),
                      ),
                      const SizedBox(height: 1200),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.runAsync(
      () => tester.binding.imageCache.statusForKey(provider).live
          ? Future<void>.delayed(const Duration(milliseconds: 15))
          : Future<void>.value(),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final effect = find.byKey(const ValueKey('living-cover-effects'));
    expect(effect, findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(effect, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(effect, findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(effect, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump();
    expect(effect, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(effect, findsOneWidget);
    scroll.jumpTo(450);
    await tester.pump();
    await tester.pump();
    expect(effect, findsNothing);
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(effect, findsOneWidget);
    flags.value = (active: false, reduce: false);
    await tester.pump();
    flags.value = (active: true, reduce: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(effect, findsNothing);
    flags.value = (active: true, reduce: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(effect, findsOneWidget);
    flags.value = (active: false, reduce: false);
    await tester.pump();
    await tester.pump();
    expect(effect, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
