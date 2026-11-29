/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 系统监控服务 —— 首页实时信息条数据源。
 *               CPU 使用率（mach host_processor_info tick 差值）、内存占用（host_statistics64）、
 *               CPU 温度与风扇转速（SMC 私有接口，多 key 尝试；不可用返回 nil，UI 显示 "--"）。
 *               注意：SMC 为未公开接口，仅做只读探测，失败静默降级不影响其他功能。
 */

import Foundation
import IOKit
import MacCleanCore
import os

/// 一次采样结果
public struct SystemStats: Sendable {
    /// CPU 使用率 0~1
    public let cpuUsage: Double
    /// 内存占用 0~1
    public let memoryUsage: Double
    /// CPU 温度（℃），SMC 不可用时为 nil
    public let cpuTemp: Double?
    /// 风扇转速（RPM），SMC 不可用时为 nil
    public let fanRPM: Int?
}

/// SMC 只读探测（温度/风扇）—— 参考 Lemon 等工具的做法：
/// 不依赖固定 key 列表，而是先读 "#KEY" 总数、按索引枚举全部 key，再按命名规则匹配：
/// CPU 温度优先 "TC"（核心温度），其次 "Tp"（CPU 邻近温度）；风扇匹配 "^F\\d+Ac$"。
/// 交互缓冲采用手写 84 字节布局（对齐官方 smc.c 的 SMCParamStruct），避免 Swift struct 对齐差异。
final class SMCReader {
    static let shared = SMCReader()
    private var connection: io_connect_t = 0
    private var available = false
    /// 枚举出的全部 key 名（一次性缓存）
    private var allKeys: [String] = []
    private let lock = NSLock()

    /// SMC 交互结构（对齐官方 smc.c 的 SMCParamStruct）
    struct SMCParam {
        var key: UInt32 = 0
        var vers: (UInt8, UInt8, UInt16, UInt16, UInt16) = (0, 0, 0, 0, 0)
        var limit: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var keyInfo: (UInt32, UInt32, UInt8) = (0, 0, 0)
        var result: Int32 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
            = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
               0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

        /// 输出 key 名（前 4 字节）
        var returnedKey: String? {
            let b = withUnsafeBytes(of: bytes) { Array($0) }
            return String(bytes: [b[0], b[1], b[2], b[3]].filter { $0 != 0 }, encoding: .ascii)
        }

        /// 输出数据字节数组
        var dataBytes: [UInt8] {
            withUnsafeBytes(of: bytes) { Array($0) }
        }
    }

    private init() {
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        var conn: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS {
            connection = conn
            available = true
        }
        IOObjectRelease(service)
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    /// 4 字符 key → 大端 UInt32
    private static func keyNumber(_ key: String) -> UInt32 {
        var value: UInt32 = 0
        let bytes = Array(key.utf8.prefix(4))
        for (index, byte) in bytes.enumerated() {
            value |= UInt32(byte) << UInt32(8 * (3 - index))
        }
        return value
    }

    /// 与 SMC 内核交互（84 字节定长结构，手工布局）：
    /// 偏移: key 0-3 / vers 4-11 / limit 12-27 / keyInfo 28-39 / result 40-43 / status 44 / data8 45 / data32 48-51 / bytes 52-83
    private struct SMCTransaction {
        var result: Int32 = 0
        var data8: UInt8 = 0
        var infoSize: UInt32 = 0
        var infoType: UInt32 = 0
        var returnedKey: String?
        var bytes: [UInt8] = []
    }

    private func transact(key: UInt32, data8: UInt8, selector: UInt32 = 3) -> (kr: Int32, t: SMCTransaction?)? {
        guard available else { return nil }
        var input = [UInt8](repeating: 0, count: 84)
        input[0] = UInt8((key >> 24) & 0xFF)
        input[1] = UInt8((key >> 16) & 0xFF)
        input[2] = UInt8((key >> 8) & 0xFF)
        input[3] = UInt8(key & 0xFF)
        input[45] = data8

        var output = [UInt8](repeating: 0, count: 84)
        var outputSize = 84
        let kr = input.withUnsafeBufferPointer { inPtr in
            output.withUnsafeMutableBufferPointer { outPtr in
                IOConnectCallStructMethod(connection, UInt32(2), inPtr.baseAddress, input.count, outPtr.baseAddress, &outputSize)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        var transaction = SMCTransaction()
        let b = Array(output)
        // 小端手工组装（官方 smc.c 结构偏移）
        transaction.result = Int32(b[40]) | Int32(b[41]) << 8 | Int32(b[42]) << 16 | Int32(b[43]) << 24
        transaction.data8 = b[45]
        transaction.infoSize = UInt32(b[28]) | UInt32(b[29]) << 8 | UInt32(b[30]) << 16 | UInt32(b[31]) << 24
        transaction.infoType = UInt32(b[32]) | UInt32(b[33]) << 8 | UInt32(b[34]) << 16 | UInt32(b[35]) << 24
        transaction.returnedKey = String(bytes: [b[0], b[1], b[2], b[3]].filter { $0 != 0 }, encoding: .ascii)
        transaction.bytes = Array(b[52..<84])
        guard transaction.result == 0 else { return (Int32(transaction.result), nil) }
        return (0, transaction)
    }

    /// 类型字符串（keyInfo 的 UInt32 大端 4 字符）
    private static func typeName(_ raw: UInt32) -> String {
        let bytes = [UInt8((raw >> 24) & 0xFF), UInt8((raw >> 16) & 0xFF), UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)]
        return String(bytes: bytes.filter { $0 != 0 }, encoding: .ascii) ?? ""
    }

    /// 读取 key 的类型与数据
    private func readKey(_ key: String) -> (type: String, bytes: [UInt8])? {
        guard let wrapped = transact(key: Self.keyNumber(key), data8: 5), let t = wrapped.t else { return nil }
        return (Self.typeName(t.infoType), Array(t.bytes.prefix(Int(t.infoSize))))
    }

    /// 按 SMC 数据类型解析数值
    private static func parseValue(type: String, bytes: [UInt8]) -> Double? {
        guard !bytes.isEmpty else { return nil }
        switch type {
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw)) / 128.0
        case "flt", "flot":
            guard bytes.count >= 4 else { return nil }
            let raw = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
            return Double(Float(bitPattern: raw))
        case "ui8":
            return Double(bytes[0])
        case "ui16", "uint16":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32", "uint32":
            guard bytes.count >= 4 else { return nil }
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        default:
            return nil
        }
    }

    /// 对外：读数值
    func readValue(_ key: String) -> Double? {
        guard let (type, bytes) = readKey(key) else { return nil }
        return Self.parseValue(type: type, bytes: bytes)
    }


    /// 诊断输出（临时排查用）：连接状态、#KEY 总数、索引枚举样本
    func diagnose() -> String {
        var lines: [String] = []
        lines.append("available=\(available), connection=\(connection)")
        let total = readValue("#KEY")
        lines.append("#KEY=\(total.map { Int($0) } ?? -1)")
        var names: [String] = []
        var failures: [String] = []
        for selector in [UInt32(1), 2, 3, 4, 5] {
            // 每个 selector 用独立新连接，避免互相污染
            let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleSMC"))
            var conn: io_connect_t = 0
            guard service != 0, IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else {
                IOObjectRelease(service)
                lines.append("selector=\(selector): 打开失败")
                continue
            }
            IOObjectRelease(service)
            var input = SMCParam()
            input.data8 = 8 // 索引枚举指令
            var output = SMCParam()
            var outputSize = MemoryLayout<SMCParam>.stride
            let kr = withUnsafeMutablePointer(to: &input) { inPtr in
                withUnsafeMutablePointer(to: &output) { outPtr in
                    IOConnectCallStructMethod(conn, selector, inPtr, MemoryLayout<SMCParam>.stride, outPtr, &outputSize)
                }
            }
            let result = output.result
            let keyName = output.returnedKey ?? ""
            IOServiceClose(conn)
            lines.append("selector=\(selector): kr=\(kr) result=\(result) key=\(keyName)")
            if kr == 0, selector == 1 {
                let hex = withUnsafeBytes(of: output) { Array($0).map { String(format: "%02x", $0) } }.chunked(into: 28).map { $0.joined(separator: " ") }.joined(separator: "\n")
                lines.append("HEX:\n\(hex)")
            }
        }
        for index in 0..<40 {
            if let wrapped = transact(key: UInt32(index), data8: 8) {
                if let t = wrapped.t {
                    names.append(t.returnedKey ?? "empty")
                } else {
                    failures.append("idx\(index):result\(wrapped.kr)")
                }
            } else {
                failures.append("idx\(index):kr失败")
            }
        }
        lines.append("枚举60个: 成功\(names.count) 失败\(failures.count) 失败样本\(failures.prefix(3))")
        lines.append("样本keys: \(names.prefix(24))")
        return lines.joined(separator: "\n")
    }
    /// 枚举全部 key 名（#KEY 总数 + 按 index 读取，一次性缓存）
    private func loadAllKeys() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if !allKeys.isEmpty { return allKeys }

        guard let total = readValue("#KEY").map({ Int($0) }), total > 0 else { return [] }
        var names: [String] = []
        for index in 0..<min(total, 2048) {
            if let wrapped = transact(key: UInt32(index), data8: 8), let t = wrapped.t, let name = t.returnedKey, name.count == 4 {
                names.append(name)
            }
        }
        allKeys = names
        MacLog.service.debugPub("[SMC] 枚举 key 完成：共 \(names.count) 个")
        return names
    }

    /// 探测 CPU 温度（TC 核心优先 → Tp 邻近 → 其他 T 开头 sp78/flt）
    func probeTemperature() -> Double? {
        let keys = loadAllKeys()
        let candidates = keys.filter { key in
            (key.hasPrefix("TC") || key.hasPrefix("Tp") || key.hasPrefix("Tg") || key.hasPrefix("T")) && !key.hasPrefix("Ts")
        }
        var fallback: Double?
        for key in candidates {
            guard let (type, bytes) = readKey(key),
                  let value = Self.parseValue(type: type, bytes: bytes),
                  value > 20, value < 120 else { continue }
            if key.hasPrefix("TC") {
                return value // CPU 核心温度最优
            }
            if key.hasPrefix("Tp") && fallback == nil {
                fallback = value // CPU 邻近温度次优
            }
        }
        return fallback
    }

    /// 探测 CPU 风扇转速（匹配 F?Ac，取第一个有效值）
    func probeFan() -> Int? {
        let keys = loadAllKeys()
        for key in keys where key.hasSuffix("Ac") && key.hasPrefix("F") {
            if let (type, bytes) = readKey(key),
               let value = Self.parseValue(type: type, bytes: bytes),
               value > 100, value < 20000 {
                return Int(value)
            }
        }
        return nil
    }
}

/// 系统监控服务（有状态：CPU tick 差值缓存）
public final class SystemMonitorService: @unchecked Sendable {

    /// 上一次 CPU tick 采样（用于差值计算）
    private var previousTicks: [Int]?
    private let lock = NSLock()

    public init() {}

    /// 采样一次
    public func sample() -> SystemStats {
        SystemStats(
            cpuUsage: sampleCPU(),
            memoryUsage: sampleMemory(),
            cpuTemp: sampleTemperature(),
            fanRPM: sampleFan()
        )
    }

    /// CPU 使用率（tick 差值）
    private func sampleCPU() -> Double {
        var processorCount: UInt32 = 0
        var processorInfo: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &processorCount, &processorInfo, &infoCount)
        guard result == KERN_SUCCESS, let info = processorInfo else { return 0 }

        var currentTicks: [Int] = []
        let coreCount = Int(processorCount)
        let strideSize = Int(CPU_STATE_MAX)
        for core in 0..<coreCount {
            let base = core * strideSize
            let user = Int(info[base + Int(CPU_STATE_USER)])
            let system = Int(info[base + Int(CPU_STATE_SYSTEM)])
            let nice = Int(info[base + Int(CPU_STATE_NICE)])
            let idle = Int(info[base + Int(CPU_STATE_IDLE)])
            currentTicks.append(user + system + nice + idle)
            currentTicks.append(user + system + nice) // busy
        }

        // 释放内核分配的内存
        let byteSize = vm_size_t(strideSize * coreCount * MemoryLayout<integer_t>.size)
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), byteSize)

        let usage: Double
        if let previous = previousTicks, previous.count == currentTicks.count {
            var totalDelta = 0
            var busyDelta = 0
            for index in stride(from: 0, to: currentTicks.count, by: 2) {
                let total = currentTicks[index] - previous[index]
                let busy = currentTicks[index + 1] - previous[index + 1]
                totalDelta += max(0, total)
                busyDelta += max(0, busy)
            }
            usage = totalDelta > 0 ? Double(busyDelta) / Double(totalDelta) : 0
        } else {
            usage = 0 // 首次采样无差值
        }
        lock.lock()
        previousTicks = currentTicks
        lock.unlock()
        return min(max(usage, 0), 1)
    }

    /// 内存占用（已用/总量）
    private func sampleMemory() -> Double {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { statsPtr in
            statsPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pageSize = UInt64(vm_kernel_page_size)
        let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * pageSize
        return total > 0 ? Double(min(used, total)) / Double(total) : 0
    }

    /// CPU 温度（CPU 传感器 key 依次尝试，取首个 20~120℃ 的合理值）
    private func sampleTemperature() -> Double? {
        return SMCReader.shared.probeTemperature()
    }

    /// CPU 风扇转速（F0 为 CPU 风扇惯例位）
    private func sampleFan() -> Int? {
        return SMCReader.shared.probeFan()
    }
}

/// 数组分块工具（诊断 hex 输出用）
extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
