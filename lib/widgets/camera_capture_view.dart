import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

class CameraCaptureView extends StatelessWidget {
  const CameraCaptureView({
    super.key,
    required this.controller,
    required this.primaryColor,
    required this.children,
    this.overlayOpacity = 0.62,
    this.strokeOpacity = 0.75,
  });

  final CameraController controller;
  final Color primaryColor;
  final List<Widget> children;
  final double overlayOpacity;
  final double strokeOpacity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreviewCover(controller: controller),
        CustomPaint(
          painter: FaceGuideOverlayPainter(
            color: primaryColor,
            overlayOpacity: overlayOpacity,
            strokeOpacity: strokeOpacity,
          ),
        ),
        ...children,
      ],
    );
  }
}

class CameraPreviewCover extends StatelessWidget {
  const CameraPreviewCover({super.key, required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final previewSize = controller.value.previewSize;

    if (previewSize == null) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final previewWidth = _isPortrait(context)
            ? previewSize.height
            : previewSize.width;
        final previewHeight = _isPortrait(context)
            ? previewSize.width
            : previewSize.height;

        // Camera sensors report previewSize in their native landscape
        // orientation. On portrait phones we swap it, then let FittedBox cover
        // the available screen. This keeps the camera texture proportional and
        // crops excess edges instead of stretching the face.
        return ClipRect(
          child: SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: previewWidth,
                height: previewHeight,
                child: CameraPreview(controller),
              ),
            ),
          ),
        );
      },
    );
  }

  bool _isPortrait(BuildContext context) {
    return MediaQuery.orientationOf(context) == Orientation.portrait;
  }
}

class FaceGuideOverlayPainter extends CustomPainter {
  const FaceGuideOverlayPainter({
    required this.color,
    required this.overlayOpacity,
    required this.strokeOpacity,
  });

  final Color color;
  final double overlayOpacity;
  final double strokeOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = FaceGuideGeometry.fromSize(size);
    final overlayPaint = Paint()
      ..color = Colors.black.withValues(alpha: overlayOpacity)
      ..style = PaintingStyle.fill;

    final overlayPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(guide.circleRect);

    canvas.drawPath(overlayPath, overlayPaint);
    canvas.drawCircle(
      guide.center,
      guide.radius,
      Paint()
        ..color = color.withValues(alpha: strokeOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
  }

  @override
  bool shouldRepaint(covariant FaceGuideOverlayPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.overlayOpacity != overlayOpacity ||
        oldDelegate.strokeOpacity != strokeOpacity;
  }
}

class FaceGuideGeometry {
  const FaceGuideGeometry({required this.center, required this.radius});

  final Offset center;
  final double radius;

  Rect get circleRect => Rect.fromCircle(center: center, radius: radius);

  static FaceGuideGeometry fromSize(Size size) {
    // One diameter value is used for both axes, so the guide stays circular on
    // 20:9 and other tall displays. The vertical cap keeps room for the status
    // panel at the bottom.
    final diameter = math.min(size.width * 0.72, size.height * 0.42);
    return FaceGuideGeometry(
      center: Offset(size.width / 2, size.height * 0.455),
      radius: diameter / 2,
    );
  }
}

class CameraImageMapper {
  const CameraImageMapper._();

  static Offset facePointToPreview({
    required Offset imagePoint,
    required Size imageSize,
    required Size previewSize,
    required CameraLensDirection lensDirection,
  }) {
    final scale = math.max(
      previewSize.width / imageSize.width,
      previewSize.height / imageSize.height,
    );
    final fittedImageSize = Size(
      imageSize.width * scale,
      imageSize.height * scale,
    );
    final cropOffset = Offset(
      (fittedImageSize.width - previewSize.width) / 2,
      (fittedImageSize.height - previewSize.height) / 2,
    );

    var dx = (imagePoint.dx * scale) - cropOffset.dx;
    final dy = (imagePoint.dy * scale) - cropOffset.dy;

    // Front cameras are mirrored for the user-facing preview. Mirror any ML
    // Kit coordinates the same way before drawing them over the preview.
    if (Platform.isAndroid && lensDirection == CameraLensDirection.front) {
      dx = previewSize.width - dx;
    }

    return Offset(dx, dy);
  }
}
