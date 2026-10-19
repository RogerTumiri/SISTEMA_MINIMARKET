import 'dart:typed_data';
import 'package:image/image.dart' as img;

// También se valida y recomprime en el servidor. Nunca se sube el original.
Uint8List compressProductPhoto(Uint8List bytes) {
  if (bytes.length > 10 * 1024 * 1024) {
    throw const FormatException('Selecciona una foto de hasta 10 MB');
  }
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const FormatException('No se pudo leer la foto');
  }
  if (decoded == null) {
    throw const FormatException('No se pudo leer la foto. Usa JPG, PNG o WebP');
  }
  if (decoded.width * decoded.height > 40000000) {
    throw const FormatException('La foto supera 40 megapíxeles');
  }
  var photo = img.bakeOrientation(decoded);
  if (photo.width > 800 || photo.height > 800) {
    photo = img.copyResize(photo,
        width: photo.width >= photo.height ? 800 : null,
        height: photo.height > photo.width ? 800 : null);
  }
  var quality = 75;
  while (true) {
    final result = img.encodeJpg(photo, quality: quality);
    if (result.length <= 150 * 1024) return result;
    if (quality > 45) {
      quality -= 10;
    } else {
      photo = img.copyResize(photo, width: (photo.width * .8).round());
    }
  }
}
