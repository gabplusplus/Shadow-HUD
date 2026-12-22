import Foundation

/// The vendor's software would send its own commands in the middle of an update.
func vendorSoftware() -> String? {
    var pids = [pid_t](repeating: 0, count: 8192); let n = Int(proc_listallpids(&pids, Int32(pids.count * 4)))
    for p in pids.prefix(max(0, n)) {
        var b = [CChar](repeating: 0, count: 1024); guard proc_name(p, &b, 1024) > 0 else { continue }
        let s = String(cString: b); if ["epomaker", "iot_driver"].contains(where: s.lowercased().contains) { return s }
    }
    return nil
}
