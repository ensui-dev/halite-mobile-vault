package dev.ensui.halite.vault

/**
 * The countdown under the title follows the period most accounts use (vault.md, "Codes that
 * change on a different schedule"); rows with another period show their own.
 */
object Countdown {
    /** Seconds a code lasts unless the account says otherwise. */
    const val DEFAULT_PERIOD = 30

    /** The period most of [periods] use. A tie goes to the shorter one, so 30 s wins over 60 s; none is 30 s. */
    fun mainPeriod(periods: Collection<Int>): Int =
        periods.groupingBy { it }.eachCount()
            .maxWithOrNull(compareBy<Map.Entry<Int, Int>> { it.value }.thenByDescending { it.key })
            ?.key ?: DEFAULT_PERIOD
}
