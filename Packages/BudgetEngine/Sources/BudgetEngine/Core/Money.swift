import Foundation

/// All money in the app is `Decimal`. Never `Double`.
public typealias Money = Decimal

public extension Decimal {
    /// Rounds for DISPLAY only. Calculations keep full precision.
    func rounded(scale: Int = 2, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }

    /// Smallest whole number that is >= self (used by the Round-Up Jar).
    var ceilingToWhole: Decimal { rounded(scale: 0, mode: .up) }

    /// Convenience for literals written as strings, e.g. `Decimal.of("3.5")`.
    static func of(_ text: String) -> Decimal {
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            preconditionFailure("Invalid decimal literal: \(text)")
        }
        return value
    }
}

public enum MoneyFormat {
    /// Rounded to 0.01 with no trailing zeros: 87.5, 360, 12.25. Latin digits.
    public static func plain(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.roundingMode = .halfUp
        return formatter.string(from: value.rounded() as NSDecimalNumber) ?? "\(value.rounded())"
    }
}

extension Sequence where Element == Decimal {
    /// Sum of a sequence of money values.
    public var total: Decimal { reduce(0, +) }
}

@inline(__always) func clampedAtZero(_ value: Decimal) -> Decimal { max(0, value) }
