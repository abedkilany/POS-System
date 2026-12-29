# A03 W3-10 — SET-005.invalid_boundary

- **Result:** PARTIAL / NOT_RUN. The exact branding route and implemented
  invalid-input boundaries are mapped below. The platform file-picker seam and
  incomplete media policy prevent a controlled behavioral claim.
- **Exact indexed route:** Settings organization sections invoke
  `_editOrganizationBranding(context, profile)` for the branding action
  (`lib/features/settings/settings_page_sections.dart:152-158`). The dialog
  requests one `FileType.image` file with bytes, then places the selected logo
  and footer into a full `StoreProfile` and calls
  `_saveOrganizationProfile` (`lib/features/settings/settings_page_organization_actions.dart:285-457`).
  This is the logo/branding function; currency decimal clamping is unrelated.
- **Source-defined invalid boundaries and witness:** A picker cancellation or
  empty selection returns without changing pending logo state
  (`settings_page_organization_actions.dart:362-364`). The extracted pure
  `validateOrganizationLogoByteLength` helper classifies null and zero bytes
  as unavailable, accepts exactly `2 * 1024 * 1024`, and rejects one byte over
  the cap. The UI uses this decision and shows the existing `logo_too_large`
  snackbar only for the over-limit result. The focused witness is
  `test/runtime_audit_r17_a03_w3_set005_invalid_boundary_test.dart`; it is
  authored and NOT_RUN. The cap remains declared at the indexed UI callsite.
  The declared policy is a 2 MiB cap and an image picker, not an assertion
  about supported encodings or signature validity.
- **Unsupported/malformed boundary gap:** MIME selection is based only on the
  filename extension: jpg/jpeg → JPEG, webp → WebP, gif → GIF, and every other
  extension defaults to PNG (`:379-390`). No image signature/decode check is
  performed before the bytes are base64 encoded and saved. The save path sends
  the whole profile through `_saveProfileIntent`; `updateStoreProfile` stores
  the supplied profile/event and does not validate logo bytes or MIME
  (`settings_page_organization_actions.dart:436-457`,
  `lib/data/app_store_persistence_sync_core_maintenance.dart:356-415`).
  Therefore the source does not define whether misleading extensions,
  unsupported encodings, malformed base64 from non-UI callers, or images whose
  decoded dimensions are excessive must be rejected.
- **Prior evidence reconciliation:** `test/runtime_audit_settings_test.dart:210-240`
  contains a source-routing assertion for the `logoDataBase64` assignment and
  the literal 2 MiB cap. It verifies source text only, not picker behavior,
  exact-limit/over-limit acceptance, extension mapping, persisted rows, or
  restart. The frozen registry lists SET-005 variants as add/replace/remove,
  old invoice, and restart (`docs/runtime-audit/matrices.json:69-86`); it does
  not define the invalid media policy needed to claim unsupported-format
  rejection.
- **Boundary and continuation:** The pure byte-length rule is now independently
  testable. A controlled picker result injection is still not exposed because
  the dialog calls `FilePicker.platform.pickFiles` directly. The product owner
  must specify accepted formats and whether to validate signatures, dimensions,
  malformed input, and direct profile writes. After that policy is defined,
  introduce a picker seam and verify approved formats, misleading extensions,
  and persisted profile/event postimages. Keep PARTIAL / NOT_RUN for these
  unresolved media cases; the source-defined byte-size boundary has a focused
  authored witness but no executed result.
