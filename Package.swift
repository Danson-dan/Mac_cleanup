// swift-tools-version:5.10
//
// MacClear 主包定义
// 说明：纯 SwiftPM 结构（无 xcodeproj），GUI 与 CLI 均为可执行目标；
//      零第三方依赖，减少构建不确定性；发布时用 Scripts/make_app.sh 打包 .app。

import PackageDescription

let package = Package(
    name: "MacClear",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "macclear", targets: ["MacClearCLI"]),
        .executable(name: "MacClearApp", targets: ["MacClearApp"])
    ],
    targets: [
        // 公共基础：数据模型、日志、保护路径、错误类型
        .target(name: "MacClearCore"),
        // 受管废纸篓：删除先入恢复区，30 天可还原
        .target(name: "RestoreKit", dependencies: ["MacClearCore"]),
        // 规则引擎：系统垃圾规则加载与匹配
        .target(name: "RuleKit", dependencies: ["MacClearCore"], resources: [.process("Resources")]),
        // 扫描引擎：并发目录遍历、元数据枚举
        .target(name: "ScannerKit", dependencies: ["MacClearCore"]),
        // 卸载引擎：应用发现 / 残留匹配
        .target(name: "UninstallKit", dependencies: ["MacClearCore", "ScannerKit"]),
        // AI Agent 目录注册表与扫描器（核心差异化）
        .target(name: "AgentRegistryKit", dependencies: ["MacClearCore", "ScannerKit"]),
        // 哈希引擎：文件内容哈希 + 图像感知哈希
        .target(name: "HashKit", dependencies: ["MacClearCore"]),
        // 业务编排：扫描→测量→清理全流程（GUI 与 CLI 共用）
        .target(name: "MacClearServices", dependencies: [
            "MacClearCore", "RestoreKit", "RuleKit", "ScannerKit", "UninstallKit", "AgentRegistryKit", "HashKit"
        ]),
        // 命令行工具
        .executableTarget(name: "MacClearCLI", dependencies: ["MacClearServices"]),
        // GUI 应用（SwiftUI）
        .executableTarget(name: "MacClearApp", dependencies: ["MacClearServices", "RestoreKit", "UninstallKit", "AgentRegistryKit"]),

        // 测试目标
        .testTarget(name: "MacClearCoreTests", dependencies: ["MacClearCore"]),
        .testTarget(name: "RestoreKitTests", dependencies: ["RestoreKit"]),
        .testTarget(name: "RuleKitTests", dependencies: ["RuleKit"]),
        .testTarget(name: "ScannerKitTests", dependencies: ["ScannerKit"]),
        .testTarget(name: "UninstallKitTests", dependencies: ["UninstallKit"]),
        .testTarget(name: "HashKitTests", dependencies: ["HashKit"])
    ]
)
