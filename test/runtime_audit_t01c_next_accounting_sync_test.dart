// R18 accounting sync witnesses are composed from the pinned, focused source
// witnesses below. They exercise the indexed production writers, authorized
// same-company snapshot/delta routes, independent receiver SQLite readback,
// foreign-store rejection, and repeat delta application without running here.
import 'runtime_audit_r17_a01_w2_acc012_sync_test.dart' as acc012;
import 'runtime_audit_r17_a01_w2_acc013_sync_test.dart' as acc013;
import 'runtime_audit_r17_a01_w3_acc017_sync_test.dart' as acc017;
import 'runtime_audit_r17_a01_w3_acc018_sync_test.dart' as acc018;
import 'runtime_audit_r17_a01_w3_acc019_sync_test.dart' as acc019;

void main() {
  acc012.main();
  acc013.main();
  acc017.main();
  acc018.main();
  acc019.main();
}
