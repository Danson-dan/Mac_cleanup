/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 设置页 —— 恢复区保留天数、danger 解锁开关、白名单管理。
 *               注意：danger 解锁默认关闭，解锁后 UI 才允许勾选 danger 项。
 */

import SwiftUI
import AppKit
import MacClearCore
import MacClearServices

struct SettingsView: View {

    /// 保留天数（UserDefaults 持久化）
    @State private var retentionDays = UserDefaults.standard.integer(forKey: "macclear.restore.retentionDays").clamped(min: 1)
    /// danger 解锁
    @State private var dangerUnlocked = WhitelistManager.isDangerUnlocked
    /// 白名单
    @State private var whitelistPaths = WhitelistManager.allPaths()

    var body: some View {
        Form {
            Section("恢复区") {
                Stepper(value: $retentionDays, in: 7...90) {
                    HStack {
                        Text("保留天数")
                        Spacer()
                        Text("\(retentionDays) 天")
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: retentionDays) { _, newValue in
                    UserDefaults.standard.set(newValue, forKey: "macclear.restore.retentionDays")
                    MacLog.app.infoPub("[设置] 恢复区保留天数改为 \(newValue) 天")
                }
                Text("超过保留期的清理项会在应用启动时自动清除")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("危险项") {
                Toggle("解锁 danger 级清理项", isOn: $dangerUnlocked)
                    .onChange(of: dangerUnlocked) { _, newValue in
                        WhitelistManager.isDangerUnlocked = newValue
                    }
                Text("danger 级包含 AI 会话记录、应用配置等敏感数据。解锁后仍默认不勾选，请逐项确认。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("白名单（永不扫描、永不清理）") {
                if whitelistPaths.isEmpty {
                    Text("暂无白名单路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(whitelistPaths, id: \.self) { path in
                        HStack {
                            Text(path)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("移除") {
                                WhitelistManager.remove(path: path)
                                whitelistPaths = WhitelistManager.allPaths()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                Button("添加目录…") { addWhitelistDirectory() }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 通过系统目录选择框添加白名单
    private func addWhitelistDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.message = "选择要加入白名单的目录或文件"
        if panel.runModal() == .OK, let url = panel.url {
            WhitelistManager.add(path: url.path)
            whitelistPaths = WhitelistManager.allPaths()
        }
    }
}
