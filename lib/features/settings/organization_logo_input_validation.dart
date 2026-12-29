enum OrganizationLogoInputValidation {
  unavailable,
  tooLarge,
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
