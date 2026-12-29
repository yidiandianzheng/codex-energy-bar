import SwiftUI

/// Semantic type roles at size level 1. EnergyPanelLayout scales the whole panel once.
/// Components select a role; new sizes and weights belong here, not in individual views.
enum EnergyTypography {
    enum Reminder {
        static let icon = Font.title
        static let heading = Font.title2
        static let caption = Font.caption
        static let callout = Font.callout
        static let headline = Font.headline
        static let body = Font.body
        static let tipTitle = Font.system(size: 23, weight: .semibold)
        static let tipDetail = Font.system(size: 17, weight: .medium)
        static let explanation = Font.system(size: 15)
        static let countdown = Font.system(size: 12, weight: .bold, design: .rounded)
        static let radarTitle = Font.system(size: 18, weight: .bold)
        static let indicator = Font.system(size: 8, weight: .medium)
        static let timerIcon = Font.system(size: 10, weight: .medium)
        static let value = Font.system(size: 11, weight: .bold)
        static let label = Font.system(size: 10)
        static let metric = Font.system(size: 14, weight: .semibold, design: .rounded)
        static let shortMetric = Font.system(size: 11, weight: .semibold, design: .rounded)
    }

    enum Mini {
        /// Mini 条是「扫一眼」的表面，字号整体比详情页小一档：
        /// 标题 9.5、数值 17、单位 11，三行合计约 39 pt，塞得进 50 pt 的行高。
        static let caption = Font.system(size: 9.5)
        static let label = Font.system(size: 9.5)
        static let sub = Font.system(size: 9.5, design: .rounded).monospacedDigit()
        static let value = Font.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit()
        static let signal = Font.system(size: 11, weight: .bold, design: .rounded).monospacedDigit()
        static let unit = Font.system(size: 11, design: .rounded)
    }

    enum Detail {
        static let caption = Font.system(size: 11)
        /// 标题栏版本信息等最低层级元数据：比 caption 更轻，不与状态文案抢层级。
        static let meta = Font.system(size: 10, design: .rounded).monospacedDigit()
        static let body = Font.system(size: 13)
        static let label = Font.system(size: 13, weight: .medium)
        static let section = Font.system(size: 13, weight: .semibold)
        static let chip = Font.system(size: 11, weight: .semibold)
        static let title = Font.system(size: 16, weight: .semibold)
        static let rowValue = Font.system(size: 15, weight: .bold, design: .rounded).monospacedDigit()
        static let gridValue = Font.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit()
        static let countdown = Font.system(size: 20, weight: .bold, design: .rounded).monospacedDigit()
        static let metric = Font.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()
        static let heroMetric = Font.system(size: 36, weight: .bold, design: .rounded).monospacedDigit()
        static let unit = Font.system(size: 20, design: .rounded)
        /// 一级页签：七个页签共用一行，420 pt 面板里每格实测预算 51.7 pt。
        /// 12 pt 时最长的「省钱灯 + 图标」要 58 pt（半粗 59 pt），必定截断；
        /// 11 pt 配 3 pt 图标间距实测最长 50 pt，留 1.7 pt 余量。缩放由整块面板统一做，
        /// 这里不靠 minimumScaleFactor 静默缩字。
        static let tab = Font.system(size: 11)
        static let selectedTab = section
    }

    enum Icon {
        static let tiny = Font.system(size: 7, weight: .semibold)
        static let small = Font.system(size: 8)
        static let compact = Font.system(size: 9, weight: .medium)
        /// 侧边条每行行首的账户图标。
        static let rail = Font.system(size: 14)
        static let standard = Font.system(size: 12, weight: .medium)
        static let section = Font.system(size: 17)
        static let metric = Font.system(size: 22)
        static let empty = Font.system(size: 26, weight: .light)
        static let statusDot = Font.system(size: 4)
    }
}
