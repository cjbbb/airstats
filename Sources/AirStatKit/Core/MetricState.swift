import Foundation

/// Why a metric could not be produced. Kept distinct from a plain `nil` so the UI can
/// explain *why* something is missing instead of silently rendering a dash.
public enum MetricFailure: Sendable, Equatable, Hashable {
    /// The hardware or OS version genuinely cannot provide this metric.
    /// Permanent for this machine — the UI should hide or grey out the module.
    case unsupported(String)
    /// The metric exists but the sample failed this cycle (transient syscall error,
    /// device disconnected, sensor asleep). The UI should show the last known value
    /// marked stale, or a dash.
    case failed(String)
    /// The user denied a permission the metric requires.
    case denied(String)
    /// Never sampled yet.
    case pending

    public var message: String {
        switch self {
        case .unsupported(let s): return s
        case .failed(let s): return s
        case .denied(let s): return s
        case .pending: return tr("正在采集…", "Collecting…")
        }
    }

    /// Preserve the raw diagnostic for probes while localizing the visible failure.
    public var displayMessage: String {
        guard AppLanguage.current == .simplifiedChinese else { return message }
        switch message {
        case "No GPU utilisation source on this Mac": return "此 Mac 无法读取 GPU 使用率"
        case "No active network interface": return "没有活跃的网络接口"
        case "Process information requires additional permission": return "读取进程信息需要额外权限"
        case "Temperature sensors are not readable on this Mac": return "此 Mac 无法读取温度传感器"
        case "No graphics device reported": return "未检测到图形设备"
        case "No Metal device available": return "没有可用的 Metal 设备"
        case "no AppleSMC service on this machine", "SMC not open": return "无法连接系统管理控制器"
        case "SMC key directory unreadable", "this Mac's SMC exposes no recognised temperature keys":
            return "无法识别此 Mac 的温度传感器"
        case "SMC stopped responding to sensor reads": return "温度传感器暂时无响应"
        case "all sensor domains are powered down": return "温度传感器已休眠"
        case "no IOBlockStorageDriver services matched": return "此 Mac 无法读取磁盘活动"
        case "IOBlockStorageDriver Statistics unreadable": return "无法读取磁盘统计数据"
        case "the kernel reported no network interfaces": return "没有可用的网络接口"
        case "sysctl could not read machine identity": return "无法读取机型信息"
        case "IOPSCopyPowerSourcesInfo returned no snapshot", "IOPSCopyPowerSourcesList returned no list":
            return "无法读取电源信息"
        case "sysctl vm.swapusage failed": return "无法读取交换空间"
        case "sysctl kern.memorystatus_vm_pressure_level failed": return "无法读取内存压力"
        default:
            switch self {
            case .pending: return message
            case .denied: return "无权读取此项数据"
            case .unsupported: return "此 Mac 不支持该指标"
            case .failed: return "暂时无法读取数据"
            }
        }
    }

    public var isPermanent: Bool {
        if case .unsupported = self { return true }
        return false
    }
}

/// A metric value that knows whether it is real, and how old it is.
///
/// The correctness rule for this app: never render a number the app is not certain
/// about. Everything flows through `MetricState`, and the UI is required to handle
/// the failure cases explicitly rather than substituting zero.
public enum MetricState<Value: Sendable & Equatable>: Sendable, Equatable {
    case value(Value)
    case failure(MetricFailure)

    public static var pending: Self { .failure(.pending) }

    public var value: Value? {
        if case .value(let v) = self { return v }
        return nil
    }

    public var failure: MetricFailure? {
        if case .failure(let f) = self { return f }
        return nil
    }

    public var isAvailable: Bool { value != nil }

    /// True when this metric will never work on this machine, so UI can hide it for good.
    public var isPermanentlyUnavailable: Bool { failure?.isPermanent ?? false }

    public func map<T>(_ transform: (Value) -> T) -> MetricState<T> {
        switch self {
        case .value(let v): return .value(transform(v))
        case .failure(let f): return .failure(f)
        }
    }
}

extension MetricState: Hashable where Value: Hashable {}

/// Monotonic time source for the whole app.
///
/// Deliberately `ContinuousClock` rather than `SuspendingClock`: it keeps counting
/// while the Mac is asleep, which is exactly what staleness detection needs on wake.
public enum Monotonic {
    private static let clock = ContinuousClock()
    public static var now: ContinuousClock.Instant { clock.now }

    public static func seconds(since instant: ContinuousClock.Instant) -> Double {
        let d = now - instant
        return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
    }
}
