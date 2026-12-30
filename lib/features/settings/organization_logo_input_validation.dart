import 'dart:typed_data';
import 'dart:ui' as ui;

enum OrganizationLogoInputValidation {
  unavailable,
  tooLarge,
  invalidImage,
  accepted,
}

OrganizationLogoInputValidation validateOrganizationLogoByteLength(
  int? byteLength, {
  required int maxBytes,
}) {
  if (byteLength == null || byteLength <= 0) {
    return OrganizationLogoInputValidation.unavailable;
  }
  if (byteLength > maxBytes) {
    return OrganizationLogoInputValidation.tooLarge;
  }
  return OrganizationLogoInputValidation.accepted;
}

/// Uses Flutter's configured image codecs so branding accepts the same formats
/// the app can display, and rejects corrupt or unsupported input before save.
Future<OrganizationLogoInputValidation> validateOrganizationLogoImage(
  Uint8List? bytes, {
  required int maxBytes,
}) async {
  final byteValidation = validateOrganizationLogoByteLength(
    bytes?.length,
    maxBytes: maxBytes,
  );
  if (byteValidation != OrganizationLogoInputValidation.accepted) {
    return byteValidation;
  }

  ui.Codec? codec;
  ui.FrameInfo? frame;
  try {
    codec = await ui.instantiateImageCodec(bytes!);
    frame = await codec.getNextFrame();
    if (frame.image.width <= 0 || frame.image.height <= 0) {
      return OrganizationLogoInputValidation.invalidImage;
    }
    return OrganizationLogoInputValidation.accepted;
  } catch (_) {
    return OrganizationLogoInputValidation.invalidImage;
  } finally {
    frame?.image.dispose();
    codec?.dispose();
  }
}
