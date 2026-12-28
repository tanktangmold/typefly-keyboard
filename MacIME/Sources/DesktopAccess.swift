import Foundation

/// 电脑版的 Access：电脑版免费（用户 2026-12-15：电脑上免费，付费只在 iPhone），没有体验期、没有购买。
/// 共用代码（Shared/Translator.swift）要用到这几个名字。
/// 手机版的 Shared/Access.swift（免费体验、买断、StoreKit）不编进电脑版，也不随电脑版源码公开（用户 2026-12-16）。
enum Access {
    static var unlocked = true
    static let trialDays = 0
    static var trialStart: Date? { nil }
    static var canTranslate: Bool { true }
    /// 手机版 1.8 起共用代码用的名字（电脑版永远免费，用不到）
    static let freeTrialDays = 0
    static var canStartTrial: Bool { false }
}
