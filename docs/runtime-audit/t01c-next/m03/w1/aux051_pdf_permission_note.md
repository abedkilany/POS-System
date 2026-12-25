# M03-W1 AUX-051 permissions note

Status effect: none. This source review does not change the central requirement status and is not a behavioral witness.

The indexed assistant PDF export action is `_exportPdf` in `lib/features/assistant/assistant_chat_page_split_02.dart`. It calls `AssistantReportExportService.exportPdf` directly and has no `requirePermission`, role check, or permission-controlled early return in the reviewed action. The UI path therefore has no existing gate to exercise as a denial or authorized-access behavior.

Keep AUX-051.permissions open as an owner/app authorization decision blocker until the expected gate is defined and implemented. No test or runtime behavior was executed; execution remains NOT_RUN.
