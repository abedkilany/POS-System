# M02-W2 manual adjustment atomicity review

The owner API performs a positive manual adjustment with a stable operation identity. A temporary SQLite trigger rejects the operation's journal insert. The witness then checks that no associated stock movement, journal, batch, application-visible product stock, or sync change remains.

The claim is limited to `INV-004.failure_atomicity`. This is source-only evidence; no test, analyzer, build, app, or Actions execution occurred. Replay and sync delivery are not claimed here.
