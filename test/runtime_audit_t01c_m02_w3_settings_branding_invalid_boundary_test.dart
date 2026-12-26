import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test(
    'AUD-T01C-M02-W3-SET-005-I-02 malformed persisted branding data retains stable identity',
    () {
      const malformedLogoData = 'legacy-logo-payload?';
      final expectedAssetId =
          'logo_${sha256.convert(utf8.encode(malformedLogoData))}';
      final profile = StoreProfile.fromJson(<String, dynamic>{
        'logoDataBase64': malformedLogoData,
        'logoFileName': 'legacy-brand-mark.png',
        'logoMimeType': 'image/png',
      });
      final reloadedProfile = StoreProfile.fromJson(profile.toJson());

      expect(profile.logoDataBase64, malformedLogoData);
      expect(profile.logoAssetId, expectedAssetId);
      expect(reloadedProfile.logoDataBase64, malformedLogoData);
      expect(reloadedProfile.logoAssetId, expectedAssetId);
      expect(profile.logoFileName, 'legacy-brand-mark.png');
      expect(profile.logoMimeType, 'image/png');
    },
  );
}
