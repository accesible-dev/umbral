// SPDX-License-Identifier: MIT
import Foundation

/// Recursos del Mac anfitrión.
public struct HostResources: Sendable, Equatable {
    public var cpuCount: Int
    /// Núcleos de rendimiento, si el sistema los informa.
    public var performanceCores: Int?
    public var memoryMB: Int
    public var freeDiskGB: Int
    public var isAppleSilicon: Bool

    public init(cpuCount: Int, performanceCores: Int?, memoryMB: Int, freeDiskGB: Int, isAppleSilicon: Bool) {
        self.cpuCount = cpuCount
        self.performanceCores = performanceCores
        self.memoryMB = memoryMB
        self.freeDiskGB = freeDiskGB
        self.isAppleSilicon = isAppleSilicon
    }

    public static func current(storageURL: URL? = nil) -> HostResources {
        let info = ProcessInfo.processInfo
        let memMB = Int(info.physicalMemory / (1024 * 1024))
        let perf = sysctlInt("hw.perflevel0.physicalcpu")
        var arm = false
        #if arch(arm64)
        arm = true
        #endif
        // Si Umbral se ejecutara con Rosetta, el proceso no es arm64 pero el Mac sí.
        if sysctlInt("sysctl.proc_translated") == 1 { arm = true }
        var free = 0
        let url = storageURL ?? FileManager.default.homeDirectoryForCurrentUser
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let cap = values.volumeAvailableCapacityForImportantUsage {
            free = Int(cap / 1_000_000_000)
        }
        return HostResources(cpuCount: info.activeProcessorCount, performanceCores: perf,
                             memoryMB: memMB, freeDiskGB: free, isAppleSilicon: arm)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let rc = sysctlbyname(name, &value, &size, nil, 0)
        return rc == 0 ? Int(value) : nil
    }
}

/// Recomendaciones de recursos para usuarios sin conocimientos técnicos.
public enum ResourceAdvisor {
    public struct Recommendation: Equatable, Sendable {
        public var cpuCount: Int
        public var memoryMB: Int
        public var diskGB: Int
    }

    /// - Núcleos: la mitad de los del Mac, entre 2 y 8.
    /// - Memoria: la mitad de la del Mac, redondeada a GB, entre 4 y 16 GB,
    ///   dejando siempre al menos 4 GB para macOS.
    /// - Disco: 64 GB si hay espacio; nunca más de lo libre menos 20 GB.
    public static func recommend(for host: HostResources) -> Recommendation {
        let cpu = min(8, max(2, host.cpuCount / 2))
        var memGB = host.memoryMB / 1024 / 2
        memGB = min(16, max(4, memGB))
        let maxForGuest = max(4, host.memoryMB / 1024 - 4)
        memGB = min(memGB, maxForGuest)
        var disk = 64
        if host.freeDiskGB > 0 {
            disk = min(disk, max(ConfigurationValidator.minDiskGB, host.freeDiskGB - 20))
        }
        return Recommendation(cpuCount: min(cpu, max(2, host.cpuCount - 1)), memoryMB: memGB * 1024, diskGB: disk)
    }

    /// Espacio mínimo libre recomendado antes de empezar (ISO + disco inicial).
    public static let minimumFreeGBForInstall = 40
}
