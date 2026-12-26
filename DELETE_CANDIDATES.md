# Final Delete Candidates — Owner Approval Required

**Recommendation: all 53 archived branch refs are safe candidates for deletion after owner approval, with the M04 dependency map retained.** No branch or tag has been deleted. Each branch head is preserved by the annotated tag and full SHA in `ARCHIVE_MANIFEST.csv`; `DEPENDENCY_AUDIT.csv` supplies the exact replacement for every legacy branch-name reference found in retained audit documents. No matching branch-name reference was found outside `docs/runtime-audit` in the retained refs.

The 53 candidates are listed below. Per-branch SHA, tag, reference locations, and recommendation are in `DEPENDENCY_AUDIT.csv`. Where a resume document still names a deleted branch, restore from its archive tag using `RESTORE_GUIDE.md` or use the full SHA directly. Architect branches were not modified.

- `audit/t01c/architect-review` → `archive/t01c/audit--t01c--architect-review-9adeb3c9066a` → `9adeb3c9066a58238a3ffd99f922bf100dad2917`
- `audit/t01c/evidence-repair` → `archive/t01c/audit--t01c--evidence-repair-b621e7efb353` → `b621e7efb353d42f00a1fa99c1ae7e238adb425b`
- `audit/t01c/m01/integration` → `archive/t01c/audit--t01c--m01--integration-a50e6b0c8f0e` → `a50e6b0c8f0e4a33bc179583a179c59261ebb003`
- `audit/t01c/m01/w01` → `archive/t01c/audit--t01c--m01--w01-9f65f04fa7fe` → `9f65f04fa7fedc9dc74be5c22ad8310a8d0fd8b9`
- `audit/t01c/m01/w02` → `archive/t01c/audit--t01c--m01--w02-9556de7a86e4` → `9556de7a86e48dcc7312e0b8813bfb46678de9f2`
- `audit/t01c/m01/w03` → `archive/t01c/audit--t01c--m01--w03-be0f3b5b6626` → `be0f3b5b6626bcf9645622047501aa1874d1f9b0`
- `audit/t01c/m01/w04` → `archive/t01c/audit--t01c--m01--w04-6f2ccb8083a7` → `6f2ccb8083a785034a64110f2c8625eaf325bad2`
- `audit/t01c/m01/w05` → `archive/t01c/audit--t01c--m01--w05-b3ebcc7cfeda` → `b3ebcc7cfeda9849e0953ceea63c41e1f80a42ec`
- `audit/t01c/m01/w06` → `archive/t01c/audit--t01c--m01--w06-29d949593b0a` → `29d949593b0ab015f7c9b707dc34daf0198a8fd8`
- `audit/t01c/m01/w07` → `archive/t01c/audit--t01c--m01--w07-1d0060354469` → `1d0060354469fdd1ff9e31d4e444f84447ecd033`
- `audit/t01c/m01/w08` → `archive/t01c/audit--t01c--m01--w08-c49584ff7a16` → `c49584ff7a16f16921f65c5385b2029b604be21b`
- `audit/t01c/m02/integration` → `archive/t01c/audit--t01c--m02--integration-44a9c1eff827` → `44a9c1eff827f51a37035f45343b8f130b1caf61`
- `audit/t01c/m02/w09` → `archive/t01c/audit--t01c--m02--w09-8e21290910af` → `8e21290910afb55ca714df9725fd673c88be64dc`
- `audit/t01c/m02/w10` → `archive/t01c/audit--t01c--m02--w10-620119fe8537` → `620119fe8537f593e0114be9d721182b243aec1d`
- `audit/t01c/m02/w11` → `archive/t01c/audit--t01c--m02--w11-637081c527ad` → `637081c527aded0938d048648c3e806bc5574b68`
- `audit/t01c/m02/w12` → `archive/t01c/audit--t01c--m02--w12-8de78e446ff0` → `8de78e446ff09645f46a15f537b5fea427a3b802`
- `audit/t01c/m02/w13` → `archive/t01c/audit--t01c--m02--w13-3eac641ef550` → `3eac641ef5503aabfb5a5be45fbf4ea002219a15`
- `audit/t01c/m02/w14` → `archive/t01c/audit--t01c--m02--w14-1ccc3e712b6b` → `1ccc3e712b6b57b03c09c5b4c61e00702b3e5994`
- `audit/t01c/m02/w15` → `archive/t01c/audit--t01c--m02--w15-b928bdd2769a` → `b928bdd2769aeb6673da9c183ed1074743c2dc24`
- `audit/t01c/m02/w16` → `archive/t01c/audit--t01c--m02--w16-31ba4d3f2523` → `31ba4d3f2523ae3062970b9360e2209c54160859`
- `audit/t01c/m03/integration` → `archive/t01c/audit--t01c--m03--integration-8e696b0c3988` → `8e696b0c398818739a3b26b109071cd8eda0e28c`
- `audit/t01c/m03/w17` → `archive/t01c/audit--t01c--m03--w17-fbddc6f7be3a` → `fbddc6f7be3a4c4027b8e8ef7f1b8ef987fc5b2b`
- `audit/t01c/m03/w18` → `archive/t01c/audit--t01c--m03--w18-1ee3d9a9460b` → `1ee3d9a9460be2c933b6fd98bd108120a379124b`
- `audit/t01c/m03/w19` → `archive/t01c/audit--t01c--m03--w19-348f972992ba` → `348f972992ba793124686314cccb9b6cc8a4c90f`
- `audit/t01c/m03/w20` → `archive/t01c/audit--t01c--m03--w20-680c13c8a971` → `680c13c8a9713e897a560de961a3326bf0839504`
- `audit/t01c/m03/w21` → `archive/t01c/audit--t01c--m03--w21-6f4f9b3535ea` → `6f4f9b3535ea04b7b0e79d8bc794dac8bc61ee75`
- `audit/t01c/m03/w22` → `archive/t01c/audit--t01c--m03--w22-f6f20c023cd8` → `f6f20c023cd8758afff9414361019055f18b729c`
- `audit/t01c/m03/w23` → `archive/t01c/audit--t01c--m03--w23-e9e31f637269` → `e9e31f637269eea4b04c181827812cebc61d0a51`
- `audit/t01c/m03/w24` → `archive/t01c/audit--t01c--m03--w24-278c1817e2d0` → `278c1817e2d00c033791f2012d8916238db357e2`
- `audit/t01c/next/m01/integration` → `archive/t01c/audit--t01c--next--m01--integration-beb5efd7140c` → `beb5efd7140c6a46b83bfaec94a0fac63dced8f7`
- `audit/t01c/next/m01/w1` → `archive/t01c/audit--t01c--next--m01--w1-6f20a2fbb0ea` → `6f20a2fbb0eab8237244361781764288b17c135a`
- `audit/t01c/next/m01/w1-active-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w1-active-2026-12-25-666af6e2df9f` → `666af6e2df9f848f7629962440a81619f603c67f`
- `audit/t01c/next/m01/w1-resume-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w1-resume-2026-12-25-547159fddb0d` → `547159fddb0df2c9342da2414b0a41fa9d10ef7e`
- `audit/t01c/next/m01/w2` → `archive/t01c/audit--t01c--next--m01--w2-805b864d4057` → `805b864d4057062f53cc6018be88fdda0388561f`
- `audit/t01c/next/m01/w2-active-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w2-active-2026-12-25-bc97c1272f4f` → `bc97c1272f4f522b4a6f07fefb2e8028a3492407`
- `audit/t01c/next/m01/w2-resume-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w2-resume-2026-12-25-0c8e6743cadd` → `0c8e6743caddf6b5230f0054f43e68cd31362093`
- `audit/t01c/next/m01/w3` → `archive/t01c/audit--t01c--next--m01--w3-f5090ea38168` → `f5090ea38168481268431a81657ba95dad1b66d5`
- `audit/t01c/next/m01/w3-active-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w3-active-2026-12-25-c81e98754d2c` → `c81e98754d2c2de53994746c813b7f02a06514b2`
- `audit/t01c/next/m01/w3-resume-2026-12-25` → `archive/t01c/audit--t01c--next--m01--w3-resume-2026-12-25-a1017d64d641` → `a1017d64d641e79805305cb3d76a121fc6255594`
- `audit/t01c/next/m02-w1` → `archive/t01c/audit--t01c--next--m02-w1-ce598f55d02d` → `ce598f55d02d775f4864a8597df92ba4d3a95c43`
- `audit/t01c/next/m02-w2` → `archive/t01c/audit--t01c--next--m02-w2-40fd2a6c3369` → `40fd2a6c33690c5284858978c87e3d354d7c6682`
- `audit/t01c/next/m02-w3` → `archive/t01c/audit--t01c--next--m02-w3-d944c6802977` → `d944c6802977501620b7ff19cf3664c2db1fbcec`
- `audit/t01c/next/m02/integration` → `archive/t01c/audit--t01c--next--m02--integration-34284ad55ac0` → `34284ad55ac0aa5ae508ea1730bae77930c98a6e`
- `audit/t01c/next/m02/w2` → `archive/t01c/audit--t01c--next--m02--w2-d9b4dff74c1b` → `d9b4dff74c1bedd2409a87c1c89bc4427d69eb34`
- `audit/t01c/next/m02/w3` → `archive/t01c/audit--t01c--next--m02--w3-5c40779d4d20` → `5c40779d4d20581f4cd461c70d2e76e67fb0c007`
- `audit/t01c/next/m03/integration` → `archive/t01c/audit--t01c--next--m03--integration-0b06fe65a98c` → `0b06fe65a98cacf3655322107dd71ae35c5c075b`
- `audit/t01c/next/m03/w1` → `archive/t01c/audit--t01c--next--m03--w1-c64420691bfa` → `c64420691bfa90beab656769956b6ea97363d322`
- `audit/t01c/next/m03/w1-resume` → `archive/t01c/audit--t01c--next--m03--w1-resume-d54aba65d88d` → `d54aba65d88dc8f35f290f6dc4849467e0381bc0`
- `audit/t01c/next/m03/w2` → `archive/t01c/audit--t01c--next--m03--w2-c92f0cbbcce6` → `c92f0cbbcce6ce01e18b5aaf8d174ec11309b004`
- `audit/t01c/next/m03/w2-resume` → `archive/t01c/audit--t01c--next--m03--w2-resume-65e3eab3d089` → `65e3eab3d089032548d002c752a6f4e06a3972ea`
- `audit/t01c/next/m03/w3` → `archive/t01c/audit--t01c--next--m03--w3-7f4858c9abb7` → `7f4858c9abb700facff3d6f7963683b3608800d1`
- `audit/t01c/next/m03/w3-resume` → `archive/t01c/audit--t01c--next--m03--w3-resume-de4a325aaf0c` → `de4a325aaf0c98b538c31b0a8f4cfaf1ede3a419`
- `audit/t01c/preparation` → `archive/t01c/audit--t01c--preparation-d0d097c474d1` → `d0d097c474d1e33cbb9852edf1facc1bd6d52eb3`

## Conditions

- Owner approves the deletion list.
- Keep `audit/t01c/m04/branch-audit`, `ARCHIVE_MANIFEST.csv`, `DEPENDENCY_AUDIT.csv`, and all 53 tags.
- Before each deletion, compare the live branch head to `original_head_sha` in the manifest. Stop if any SHA differs.
- Use the tag/SHA replacement instead of the removed branch name for any future continuation; restore a writable branch from the tag when work must continue.

Suggested command after approval and final SHA recheck: `git push origin --delete <branch-name>`. It was not run.
