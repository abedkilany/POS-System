# M02-W2 costing method static review

The witness exercises the costing-method setter through the inventory API, then reads `costing_method_history` directly from SQLite and checks one active FIFO row with the requested reason. It addresses only `INV-003.physical_reads_writes`; it makes no claim about costing calculations, peer sync, retry identity, restart, or broader owner policy.

This is source-only evidence. No test, analyzer, build, app, or Actions execution occurred.
