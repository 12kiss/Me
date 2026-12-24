import 'package:barcode/barcode.dart';
import 'package:material_ui/material_ui.dart';

/// Un QR code dessiné dans l'application : la clé ne part sur aucun site.
class QrCode extends StatelessWidget {
  const QrCode({super.key, required this.data, this.size = 200});
  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR code à scanner',
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: CustomPaint(size: Size.square(size), painter: _QrPainter(data)),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.data);
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final element in Barcode.qrCode().make(
      data,
      width: size.width,
      height: size.height,
    )) {
      if (element is BarcodeBar && element.black) {
        canvas.drawRect(
          Rect.fromLTWH(
            element.left,
            element.top,
            element.width,
            element.height,
          ),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.data != data;
}
