# M02-W2 continuation 28

**Prior head:** `70ac13c5084cd96a46f7df99edd4b72a11789a8c`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## PRD-002.calculation remains PARTIAL

The product dialog owns price/margin arithmetic: `_syncMarginFromPrice` converts both price and cost to USD reference values before deriving the margin, and `_syncPriceFromMargin` computes the reciprocal price and converts back to the selected currency (`lib/features/products/products_page_methods_03.dart:13-51`). On save, the form parses price and cost, converts each through the store profile, and constructs async price-save callbacks for the base price, overrides, and sale-unit drafts (`:107-145,207-261`). The ProductsPage owner awaits those callbacks after saving the product (`lib/features/products/products_page_methods_02.dart:567-584`).

The existing pricing behavior file, `test/runtime_audit_pricing_test.dart:1-190`, verifies price-list independence, override persistence, and bulk price adjustments through catalog APIs. It does not exercise the product dialog’s margin arithmetic, selected-currency conversion, or sale-unit draft conversion. Those owner-level pricing tests cannot certify this edit-form calculation axis. No exact form route fixture or current behavioral assertion for these calculations was found; the row remains `PARTIAL` / `NOT_RUN` pending a form interaction with fixture-derived amount/unit expectations and independent review.
