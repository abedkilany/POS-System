import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/settings/organization_logo_input_validation.dart';

void main() {
  const maxLogoBytes = 2 * 1024 * 1024;

  test(
    'AUD-T01C-R17-A03-W3-SET-005-IB-01 logo byte limit rejects empty and over-limit inputs',
    () {
      expect(
        validateOrganizationLogoByteLength(null, maxBytes: maxLogoBytes),
        OrganizationLogoInputValidation.unavailable,
      );
      expect(
        validateOrganizationLogoByteLength(0, maxBytes: maxLogoBytes),
        OrganizationLogoInputValidation.unavailable,
      );
      expect(
        validateOrganizationLogoByteLength(maxLogoBytes, maxBytes: maxLogoBytes),
        OrganizationLogoInputValidation.accepted,
      );
      expect(
        validateOrganizationLogoByteLength(
          maxLogoBytes + 1,
          maxBytes: maxLogoBytes,
        ),
        OrganizationLogoInputValidation.tooLarge,
      );
    },
  );
}
