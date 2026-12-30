# R18 Batch 27 — central static integration round 1 (2026-12-30)

Parent central head: `45e3587f41e00f3c873881cdc348641c2d00c9c3`. Six architect heads were unchanged from intake. All comparisons against `cfd7d024ca7cda609101319cdbfd89bb0b3781ac`. Integrated exact candidate blobs only for groups without identified cross-file blockers, plus two surgically extracted A03 local/auth-status changes. This is candidate-source integration on the isolated central review branch, **not semantic acceptance, runtime verification, deployment or main merge**.

| Architect | Published changed-path occurrences | Exact blobs integrated | Partial blobs integrated | Held paths |
|---|---:|---:|---:|---:|
| A01 | 14 | 14 | 0 | 0 |
| A02 | 25 | 22 | 0 | 3 |
| A03 | 18 | 6 | 2 | 10 |
| A04 | 56 | 29 | 0 | 27 |
| A05 | 22 | 19 | 0 | 3 |
| A06 | 16 | 11 | 0 | 5 |
| Total | 151 | 101 | 2 | 48 |

The two partial blobs also contain excluded hunks. A03/A04 both changed account_auth_service.dart; the central result preserves the baseline account-operation and session-refresh behavior and includes only A03's device-access result/check method. The A03 AppStore authentication file includes only the remote-logout diagnostic, preserving baseline owner-profile behavior. No whole-file overwrite of competing changes.

## Concrete holds

- A02 admin server mutations: reset handler generates a fresh random legacy ID when Flutter has not supplied a stable one; subscriber update falls back to a payload hash, conflating separate deliberate identical actions. Retain the existing server endpoints until one scoped intent and reconciliation contract reaches the client and server. UI ambiguity/reload handling is integrated separately; admin API witness held.
- A03 remote-auth/credential migration group: login page stores a request ID per fixed global operation key; definitive rejection or changed intent has no demonstrated safe reset/reconciliation, and registration hashes a password into a durable unkeyed request fingerprint. Registration, owner change, reset, migration and corresponding witnesses held together, not discarded. Local device access and local logout diagnostic integrated separately. Base `server_api/sync/device-access.js` exists and authenticates store/branch/device grant, while the local scalar atomic write and diagnostic method signatures are present.
- A04 entitlement refresh: candidate updates planAllowed only when non-null, so a previously true UI entitlement can survive failed recheck despite the owner-approved unavailable boundary; existing retry witness always returns a successful MockClient response and no rotated tokens. Keep auth refresh source, receipt schema and related tests together for review. The A04 session receipt lookup must also revalidate active session/entitlement before returning a cached credential result.
- A04 pairing: `sync_setup_page_pairing.dart` dereferences nullable `LocalDatabaseService.getString(...).trim()` (baseline signature returns String?), retains a pending fingerprint even on terminal invalid/expired codes, and server claim replay returns before store/Direct entitlement checks. Server create deletes claimed rows, undermining replay after another generation. Hold pairing source/interfaces/settings and their dependent witnesses as one group. Other core sync, rollback, queue and local identity changes are candidate-integrated independently.
- A05 recovery-claim endpoint: replay branch accepts same device tuple and returns empty oldHostDeviceId rather than a durable claim receipt; must verify original transfer outcome and authority before replaying credential result. Hold endpoint and peer recovery witness. A05 generated FILE_INDEX snapshot describes only its isolated branch, so it was excluded and needs regeneration against integrated tree.
- A06 print receipt group: scope is constructed from mutable profile name/phone/address rather than stable store identity; corrupt stored receipt silently becomes empty, permitting unknown-outcome redispatch. Hold receipt service, delivery and barcode UI group and dependent tests pending durable fail-closed scope. Other monitoring/update/report candidate files integrated separately.

## Checks and limitations

- All selected paths are distinct; independent branch comparisons verified exact blob identifiers. Checked newly introduced Dart relative and package:ventio imports against the central tree plus selected path set (no missing imported paths found).
- Candidate files may still contain semantic/compile faults; static intake is not full per-key review. No Tests, Analyzer, Build, app, Actions or main merge. The 206-key assignment plan, current ledger and summary are intentionally unchanged.
- Authoritative T01c status remains 3,220 / 3,426 applicable ACCEPTED_NOT_RUN (93.9872%), 206 open (111 PARTIAL, 95 MISSING), 2 owner-approved N/A. **Zero new acceptances** in this integration round.
- Manifest: [R18_BATCH27_INTEGRATION_ROUND1_MANIFEST.csv](R18_BATCH27_INTEGRATION_ROUND1_MANIFEST.csv). All original architect commits preserved and explicitly identified; held files must be reconsidered by dependency group, not silently dropped.
- Next: independently review exact case contracts against the integrated candidate witnesses, repair held groups, then regenerate project index and update accepted rows only after exact evidence review. Runtime gates remain NOT_RUN.

## Pinned architect heads
- A01: `26693e11cca70a87f714c56df145393e8f553be0`
- A02: `91cb77b77194490675cadae54eebbced04328fa1`
- A03: `da82d7a4bd988fc02ed914b3f021f266534ae16e`
- A04: `9f3094ea26b48a7525d89d9aa78a7bee20e68f0d`
- A05: `b7cda66b2e74a8c067f13a2ac1b67bf9548cb8ff`
- A06: `9a3095e275d8b84721f11e5d79cd323a08d1f391`
