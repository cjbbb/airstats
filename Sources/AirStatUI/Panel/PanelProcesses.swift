import AirStatKit
import Foundation

extension ProcessSnapshot {
    func topRows(for module: PanelModule) -> [ProcessRow] {
        func score(_ row: ProcessRow) -> Double {
            switch module {
            case .cpu: return row.cpuPercent
            case .memory: return Double(row.memoryBytes)
            case .gpu: return row.gpuPercent ?? 0
            default: return 0
            }
        }
        return Array(processes.filter { score($0) > 0 }.sorted {
            let a = score($0), b = score($1)
            return a == b ? $0.pid < $1.pid : a > b
        }.prefix(PanelSettings.processRowCount))
    }
}

extension ProcessRow {
    var canTerminate: Bool { pid > 1 && pid != getpid() && startTime != nil }

    func terminate(force: Bool) -> Bool {
        guard canTerminate, let startTime else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == geteuid(),
              startTime == Date(timeIntervalSince1970: Double(info.pbi_start_tvsec)
                                  + Double(info.pbi_start_tvusec) / 1_000_000) else { return false }
        return Darwin.kill(pid, force ? SIGKILL : SIGTERM) == 0
    }
}
