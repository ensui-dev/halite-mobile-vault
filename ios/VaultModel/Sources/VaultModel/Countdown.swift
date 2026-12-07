/// The countdown under the title follows the period most accounts use (vault.md, "Codes that
/// change on a different schedule"); rows with another period show their own.
public enum Countdown {
    /// Seconds a code lasts unless the account says otherwise.
    public static let defaultPeriod = 30

    /// The period most of [periods] use. A tie goes to the shorter one, so 30 s wins over 60 s; none is 30 s.
    public static func mainPeriod(_ periods: [Int]) -> Int {
        let counts = Dictionary(periods.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key ?? defaultPeriod
    }
}
