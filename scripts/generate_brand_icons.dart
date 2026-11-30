import 'dart:io';
import 'package:image/image.dart' as img;

void main() {
  final logo = img.decodePng(File('assets/albaik_logo.png').readAsBytesSync())!;
  void write(String path, int size, double fraction) {
    final width = (size * fraction).round();
    final scaled = img.copyResize(logo, width: width, interpolation: img.Interpolation.average);
    final icon = img.Image(width: size, height: size);
    img.fill(icon, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(icon, scaled, dstX: (size - scaled.width) ~/ 2,
        dstY: (size - scaled.height) ~/ 2);
    File(path)..createSync(recursive: true)..writeAsBytesSync(img.encodePng(icon));
  }
  write('assets/albaik_app_icon.png', 512, .86);
  write('web/favicon.png', 48, .86);
  for (final size in [192, 512]) {
    write('web/icons/Icon-$size.png', size, .86);
    write('web/icons/Icon-maskable-$size.png', size, .70);
  }
}
