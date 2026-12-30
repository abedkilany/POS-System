import 'runtime_audit_r17_a04_w3_aux069_postclaim_concurrency_test.dart'
    as concurrency;
import 'runtime_audit_r17_a04_w3_aux069_snapshot_cross_module_test.dart'
    as crossModule;
import 'runtime_audit_r17_a04_w3_aux069_snapshot_failure_atomicity_test.dart'
    as failureAtomicity;

void main() {
  concurrency.main();
  crossModule.main();
  failureAtomicity.main();
}
