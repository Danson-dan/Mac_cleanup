/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 图像感知哈希 —— 相似图片检测的核心算法。
 *               v2（准确性增强）：一次缩放同时计算两种 64 位指纹：
 *               1. dHash（差值哈希）：9×8 灰度，比较水平相邻像素亮度 —— 对梯度/结构敏感；
 *               2. aHash（均值哈希）：8×8 灰度，像素与均值比较 —— 对整体明暗/内容敏感。
 *               两者结合（都需接近）可显著降低 dHash 单独的误判（不同图但梯度相似）。
 *               对缩放/轻微压缩/亮度微调鲁棒，旋转不鲁棒（v2 仍不处理旋转）。
 */

import Foundation
import CoreGraphics
import ImageIO
import MacCleanCore
import os

/// 感知哈希对（dHash + aHash）
public struct PerceptualHash: Sendable, Hashable {
    public let dHash: UInt64
    public let aHash: UInt64

    public init(dHash: UInt64, aHash: UInt64) {
        self.dHash = dHash
        self.aHash = aHash
    }

    /// 编码为字符串（dHash:aHash），用于缓存存储
    public func encoded() -> String {
        "\(dHash):\(aHash)"
    }

    /// 从缓存字符串解析（非法返回 nil）
    public static func parse(_ string: String) -> PerceptualHash? {
        let parts = string.split(separator: ":")
        guard parts.count == 2, let d = UInt64(parts[0]), let a = UInt64(parts[1]) else { return nil }
        return PerceptualHash(dHash: d, aHash: a)
    }
}

/// 图像感知哈希
public enum ImageHasher {

    /// 计算图片的 dHash（保留旧 API，兼容既有测试）
    public static func dHash64(of url: URL) -> UInt64? {
        perceptualHash(of: url)?.dHash
    }

    /// 计算图片的 dHash（从 CGImage）
    public static func dHash64(from image: CGImage) -> UInt64? {
        perceptualHash(from: image)?.dHash
    }

    /// 计算图片的双感知哈希（dHash + aHash，一次缩放完成）
    public static func perceptualHash(of url: URL) -> PerceptualHash? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return perceptualHash(from: image)
    }

    /// 从 CGImage 计算双感知哈希
    public static func perceptualHash(from image: CGImage) -> PerceptualHash? {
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

        // dHash：水平相邻像素比较（左亮于右记 1），8 行 × 8 比较 = 64 位
        var dHash: UInt64 = 0
        var dBit: UInt64 = 0
        for row in 0..<height {
            for col in 0..<(width - 1) {
                let left = UInt64(pixels[row * width + col])
                let right = UInt64(pixels[row * width + col + 1])
                if left > right { dHash |= (1 << dBit) }
                dBit += 1
            }
        }

        // aHash：8×8 区域（列 0..7）与均值比较（亮于均值记 1），64 位
        var sum = 0
        for row in 0..<8 {
            for col in 0..<8 { sum += Int(pixels[row * width + col]) }
        }
        let average = sum / 64
        var aHash: UInt64 = 0
        var aBit: UInt64 = 0
        for row in 0..<8 {
            for col in 0..<8 {
                if Int(pixels[row * width + col]) > average { aHash |= (1 << aBit) }
                aBit += 1
            }
        }

        return PerceptualHash(dHash: dHash, aHash: aHash)
    }

    /// 汉明距离（两个 64 位指纹的位差异）
    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
}
