import 'dart:async';
import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera/review_comparison.dart';
import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'widget_test.dart' show FakeHost;

class DelayedReviewHost extends FakeHost {
  final pending = Completer<PhotoHandle>();
  bool delayPreview = false;
  bool delayFull = false;
  @override
  Future<PhotoHandle> loadPhotoPreview(String id, int maximumSize) =>
      delayPreview ? pending.future : super.loadPhotoPreview(id, maximumSize);
  @override
  Future<PhotoHandle> loadLibraryPhoto(String id) =>
      delayFull ? pending.future : super.loadLibraryPhoto(id);
}

class DelayedCleanupHost extends FakeHost {
  final cleanupStarted = Completer<void>();
  final finishCleanup = Completer<void>();

  @override
  Future<void> releasePhoto(PhotoHandle photo) async {
    if (photo.id == 'old-review') {
      if (!cleanupStarted.isCompleted) cleanupStarted.complete();
      await finishCleanup.future;
    }
    await super.releasePhoto(photo);
  }
}

void main() {
  for (final fromHistory in [false, true]) {
    test(
      'Leaving ${fromHistory ? 'history' : 'library'} during cleanup cancels the pending review',
      () async {
        final host = DelayedCleanupHost()
          ..libraryResult = PhotoLibrary(
            status: 'authorized',
            photos: [LibraryPhoto(id: 'one', title: 'One')],
          );
        final camera = CameraController(host: host, register: false);
        await camera.initialize();
        final saved = PhotoHandle(
          path: 'saved.jpg',
          id: 'saved',
          unsaved: false,
        );
        camera.history.add(saved);
        camera.original = PhotoHandle(
          path: 'old.jpg',
          id: 'old-review',
          unsaved: false,
        );
        camera.selected = camera.original;
        final opening = fromHistory
            ? camera.openHistory(saved)
            : camera.openPhotoLibrary();
        await host.cleanupStarted.future;

        await camera.returnToCamera();
        expect(camera.reviewing, isFalse);
        expect(camera.canCapture, isTrue);
        final returnedPhoto = camera.original;
        host.finishCleanup.complete();
        await opening;

        expect(camera.reviewing, isFalse);
        expect(camera.reviewLoading, isFalse);
        expect(camera.original, same(returnedPhoto));
        expect(camera.libraryPhotos, isEmpty);
        expect(
          host.releasedIds,
          contains(fromHistory ? 'copy-library-original' : 'copy-one'),
        );
        expect(host.starts, 1);
        expect(host.stops, 0);
        camera.dispose();
      },
    );
  }

  test('Cancelled cleanup cannot clear a newly opened review', () async {
    final host = DelayedCleanupHost()
      ..libraryResult = PhotoLibrary(
        status: 'authorized',
        photos: [LibraryPhoto(id: 'one', title: 'One')],
      );
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    camera.original = PhotoHandle(
      path: 'old.jpg',
      id: 'old-review',
      unsaved: false,
    );
    camera.selected = camera.original;
    final opening = camera.openPhotoLibrary();
    await host.cleanupStarted.future;
    await camera.returnToCamera();
    camera.original = null;
    camera.selected = null;
    host.libraryResult = PhotoLibrary(
      status: 'authorized',
      photos: [LibraryPhoto(id: 'two', title: 'Two')],
    );
    await camera.openPhotoLibrary();
    final newPhoto = camera.original;

    host.finishCleanup.complete();
    await opening;

    expect(camera.reviewing, isTrue);
    expect(camera.reviewLoading, isFalse);
    expect(camera.original, same(newPhoto));
    expect(camera.reviewAssetId, 'two');
    expect(camera.libraryPhotos.single.id, 'two');
    expect(host.releasedIds, contains('copy-one'));
    expect(host.releasedIds, isNot(contains('copy-two')));
    camera.dispose();
  });

  test(
    'Leaving a pending preview prevents a late result reopening review',
    () async {
      final host = DelayedReviewHost()
        ..delayPreview = true
        ..libraryResult = PhotoLibrary(
          status: 'authorized',
          photos: [LibraryPhoto(id: 'one', title: 'One')],
        );
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final opening = camera.openPhotoLibrary();
      await Future<void>.delayed(Duration.zero);
      expect(camera.reviewLoading, isTrue);
      await camera.returnToCamera();
      expect(camera.reviewing, isFalse);
      host.pending.complete(
        PhotoHandle(path: 'late.jpg', id: 'late', unsaved: false),
      );
      await opening;
      expect(camera.reviewing, isFalse);
      expect(camera.reviewLoading, isFalse);
      expect(host.releasedIds, contains('late'));
      expect(host.analyses, 0);
      camera.dispose();
    },
  );

  test(
    'Full resolution is deferred and can be abandoned without changing the camera',
    () async {
      final host = DelayedReviewHost()
        ..libraryResult = PhotoLibrary(
          status: 'authorized',
          photos: [LibraryPhoto(id: 'one', title: 'One')],
        );
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.openPhotoLibrary();
      expect(host.fullLoads, 0);
      host.delayFull = true;
      final editing = camera.prepareReviewEdit(analyze: true);
      await Future<void>.delayed(Duration.zero);
      await camera.returnToCamera();
      host.pending.complete(
        PhotoHandle(path: 'full.jpg', id: 'full', unsaved: false),
      );
      expect(await editing, isFalse);
      expect(camera.reviewing, isFalse);
      expect(host.analyses, 0);
      expect(host.releasedIds, contains('full'));
      camera.dispose();
    },
  );

  testWidgets(
    'Review uses the full viewport width and exposes passive actions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.watermark = false;
      await camera.capturePhoto(review: false);
      await camera.openLatest();
      await tester.pumpAndSettle();
      final image = tester.getRect(find.byType(ReviewPhotoViewer));
      expect(image.left, 0);
      expect(image.width, 390);
      for (final action in ['Share', 'Favorite', 'Edit', 'Info', 'Delete']) {
        expect(find.byTooltip(action), findsOneWidget);
      }
      expect(find.byType(ReviewModeControls), findsNothing);
      expect(host.analyses, 0);
      expect(find.byKey(const Key('saveReviewEdits')), findsNothing);
      camera.dispose();
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'Double tap toggles photo full screen and restores controls at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = size.width > size.height
            ? const FakeViewPadding(left: 44, right: 44, bottom: 21)
            : const FakeViewPadding(top: 44, bottom: 34);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        final host = FakeHost();
        final camera = CameraController(host: host, register: false);
        await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
        await tester.pumpAndSettle();
        camera.watermark = false;
        await camera.capturePhoto(review: false);
        await camera.openLatest();
        await tester.pumpAndSettle();
        final viewer = find.byType(ReviewPhotoViewer);
        final initialBounds = tester.getRect(viewer);
        final photo = camera.selected!.id;
        final starts = host.starts;
        for (var cycle = 0; cycle < 2; cycle++) {
          await tester.tap(viewer);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(viewer);
          await tester.pumpAndSettle();
          expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isTrue);
          expect(find.byTooltip('Share'), findsNothing);
          expect(find.byTooltip('Back to camera'), findsNothing);
          expect(tester.getRect(viewer), Offset.zero & size);
          expect(camera.selected!.id, photo);
          expect(
            host.analyses,
            0,
            reason: 'Double tapping must not start zoom/edit loading',
          );
          final interaction = tester.widget<InteractiveViewer>(
            find.descendant(
              of: viewer,
              matching: find.byType(InteractiveViewer),
            ),
          );
          expect(
            interaction.transformationController!.value.getMaxScaleOnAxis(),
            1,
          );
          await tester.tap(viewer);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(viewer);
          await tester.pumpAndSettle();
          expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isFalse);
          expect(tester.getRect(viewer), initialBounds);
          expect(find.byTooltip('Share'), findsOneWidget);
          expect(find.byTooltip('Back to camera'), findsOneWidget);
        }
        await tester.tap(viewer);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(viewer);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(camera.reviewing, isTrue);
        expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isFalse);
        await tester.tap(viewer);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(viewer);
        await tester.pumpAndSettle();
        await camera.returnToCamera();
        await tester.pumpAndSettle();
        expect(camera.canCapture, isTrue);
        expect(host.starts, starts);
        await camera.openLatest();
        await tester.pumpAndSettle();
        expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        camera.dispose();
      },
    );
  }

  testWidgets('A zoomed pan does not change photos', (tester) async {
    var swipes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReviewPhotoViewer(
            before: 'missing.jpg',
            after: 'missing.jpg',
            mode: 'before',
            onSwipe: (_) => swipes++,
            onZoom: () {},
            onToggleFullScreen: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final viewer = find.byType(ReviewPhotoViewer);
    await tester.drag(viewer, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(swipes, 1);
    final center = tester.getCenter(viewer);
    final first = await tester.startGesture(center - const Offset(20, 0));
    final second = await tester.startGesture(
      center + const Offset(20, 0),
      pointer: 2,
    );
    await tester.pump();
    await first.moveTo(center - const Offset(80, 0));
    await second.moveTo(center + const Offset(80, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    await tester.drag(viewer, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(swipes, 1);
  });
}
