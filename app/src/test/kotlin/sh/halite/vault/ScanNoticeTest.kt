package sh.halite.vault

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ScanNoticeTest {
    /** Frames every 100 ms from [from] to [to] (ms), all with [scan]; the last frame's answer. */
    private fun ScanNotice.run(scan: Scan, from: Long, to: Long): Boolean {
        var shown = false
        var t = from
        while (t <= to) { shown = frame(scan, t); t += 100 }
        return shown
    }

    @Test fun showsAfterFiveSecondsOnACodeThatIsntOne() {
        val n = ScanNotice()
        assertFalse(n.run(Scan.NotASetupCode, 0, 4_900))
        assertTrue(n.run(Scan.NotASetupCode, 5_000, 5_000))
    }

    @Test fun aShortGapKeepsTheCountALongerOneRestartsIt() {
        val n = ScanNotice()
        n.run(Scan.NotASetupCode, 0, 3_000)
        n.run(Scan.Nothing, 3_100, 3_800) // under 1 s without it
        assertTrue("the count went on", n.run(Scan.NotASetupCode, 3_900, 5_000))

        val m = ScanNotice()
        m.run(Scan.NotASetupCode, 0, 3_000)
        m.run(Scan.Nothing, 3_100, 4_500) // over 1 s
        assertFalse("the count restarted", m.run(Scan.NotASetupCode, 4_600, 9_000))
        assertTrue(m.run(Scan.NotASetupCode, 9_100, 9_600))
    }

    @Test fun goesAfterTwoSecondsWithoutItOrWhenACodeIsAdded() {
        val n = ScanNotice()
        assertTrue(n.run(Scan.NotASetupCode, 0, 5_000))
        assertTrue("still within 2 s", n.run(Scan.Nothing, 5_100, 6_900))
        assertFalse(n.run(Scan.Nothing, 7_000, 7_000))

        val m = ScanNotice()
        assertTrue(m.run(Scan.NotASetupCode, 0, 5_000))
        assertFalse(m.frame(Scan.Added(1), 5_100))
    }
}
