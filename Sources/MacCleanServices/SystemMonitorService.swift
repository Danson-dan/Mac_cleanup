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

/// SMC 只读探测（温度/风扇）
final class SMCReader {
    static let shared = SMCReader()
    private var connection: io_connect_t = 0
    private var available = false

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

    /// SMC 交互参数结构（对齐 80 字节布局）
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
    }

    /// 4 字符 key → UInt32
    private static func keyNumber(_ key: String) -> UInt32 {
        var value: UInt32 = 0
        let bytes = Array(key.utf8.prefix(4))
        for (index, byte) in bytes.enumerated() {
            value |= UInt32(byte) << UInt32(8 * (3 - index))
        }
        return value
    }

    /// 读取原始数据（data8=5 为读取指令）
    private func readData(key: String) -> (type: String, bytes: [UInt8])? {
        guard available else { return nil }
        var input = SMCParam()
        input.key = Self.keyNumber(key)
        input.data8 = 5

        var output = SMCParam()
        var outputSize = MemoryLayout<SMCParam>.size
        let result = withUnsafeBytes(of: &input) { inPtr -> kern_return_t in
            withUnsafeMutableBytes(of: &output) { outPtr in
                IOConnectCallStructMethod(connection, UInt32(1), inPtr.baseAddress, MemoryLayout<SMCParam>.size, outPtr.baseAddress, &outputSize)
            }
        }
        guard result == KERN_SUCCESS, output.result == KERN_SUCCESS else { return nil }

        let typeBytes = withUnsafeBytes(of: output.keyInfo.1) { Array($0) }
        let type = String(bytes: typeBytes.reversed().filter { $0 != 0 }, encoding: .ascii) ?? ""
        var dataBytes: [UInt8] = []
        withUnsafeBytes(of: output.bytes) { raw in
            dataBytes = Array(raw.prefix(Int(output.keyInfo.2)))
        }
        return (type, dataBytes)
    }

    /// 按 SMC 数据类型解析数值
    func readValue(_ key: String) -> Double? {
        guard let (type, bytes) = readData(key: key), !bytes.isEmpty else { return nil }
        switch type {
        case "sp78":
            let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw)) / 128.0
        case "flt", "flot":
            var value: Float = 0
            if bytes.count >= 4 {
                value = Float(bitPattern: UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
            }
            return Double(value)
        case "ui8":
            return Double(bytes[0])
        case "uint16", "ui16":
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        default:
            return nil
        }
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
        let keys = ["Tp01", "Tp09", "TC0P", "TC0D", "TC0E"]
        for key in keys {
            if let value = SMCReader.shared.readValue(key), value > 20, value < 120 {
                return value
            }
        }
        return nil
    }

    /// CPU 风扇转速（F0 为 CPU 风扇惯例位）
    private func sampleFan() -> Int? {
        for key in ["F0Ac"] {
            if let value = SMCReader.shared.readValue(key), value > 0, value < 20000 {
                return Int(value)
            }
        }
        return nil
    }
}
