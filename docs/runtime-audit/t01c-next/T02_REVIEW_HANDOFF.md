# T02 handoff — Old Ventio

- Authoring milestone: 3425 of 3426 applicable requirements accepted at static review, 1 partial, 2 separately owner-approved N/A in the 3428-key ledger. No runtime result.
- Remaining mandatory item: AUX-034.reversal, Windows installed-upgrade rollback. Keep PARTIAL. Validate the previous installer publisher and exact manifest; tie to a genuinely compatible pre-update image, ensure no unsaved or post-checkpoint mutations are lost, and exercise the supported recovery in an isolated Windows installation after execution is authorized.
- T02 is the independent review of code, authored tests, and expected values. Include the prospective recovery source (Batch 43) and preceding Direct/SQL edits in the review. Pay particular attention to physical snapshot consistency, raw-file permissions and retention, process-lock behavior, corruption, and SQLite schema/version compatibility.
- Historic missing preimages (AUX-063/073/074) are retained as operational limitations in R18_RESUMPTION_REVIEW.md and r18/BATCH43_RECOVERY_SCOPE_AND_REVIEW.md. The approved technical scope is future affected operations with isolated preimage recovery. Do not fabricate original data and do not use an old image to overwrite posted history.
- Do not run tests, Analyzer, Build, app, Actions or merge Main until expressly authorized. Do not declare a final release or functional PASS.
