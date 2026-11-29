/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 图像感知哈希（dHash 差值哈希）—— 相似图片检测的核心算法。
 *               原理：缩放到 9×8 灰度图，比较水平相邻像素亮度生成 64 位指纹；
 *               两图汉明距离 ≤ 阈值（默认 8）视为相似。
 *               对缩放/轻微压缩/亮度微调鲁棒，旋转不鲁棒（v1 已够用）。
 */

import Foundation
import CoreGraphics
import ImageIO
import MacClearCore
import os

/// 图像感知哈希
public enum ImageHasher {

    /// 计算图片的 64 位 dHash
    /// - Parameter url: 图片路径
    /// - Returns: 64 位指纹（位串），失败返回 nil
    public static func dHash64(of url: URL) -> UInt64? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return dHash64(from: image)
    }

    /// 从 CGImage 计算 dHash
    public static func dHash64(from image: CGImage) -> UInt64? {
        let width = 9, height = 8
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height)

        // 水平相邻像素比较：左亮于右记 1（每行 8 个比较位 × 8 行 = 64 位）
        var hash: UInt64 = 0
        var bitIndex: UInt64 = 0
        for row in 0..<height {
            for col in 0..<(width - 1) {
                let left = UInt64(pixels[row * width + col])
                let right = UInt64(pixels[row * width + col + 1])
                if left > right {
                    hash |= (1 << bitIndex)
                }
                bitIndex += 1
            }
        }
        return hash
    }

    /// 汉明距离（两个 64 位指纹的位差异）
    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
}
