/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: SMC 探测真机验证 + 诊断输出（排查温度/风扇 key 匹配）
 */
import Testing
@testable import MacCleanServices

@Test("SMC 诊断")
func diagnoseSMC() {
    let reader = SMCReader.shared
    print("🔍 诊断:\n\(reader.diagnose())")
}
