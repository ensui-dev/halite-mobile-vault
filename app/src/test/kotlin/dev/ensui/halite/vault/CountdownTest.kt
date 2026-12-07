package dev.ensui.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Test

class CountdownTest {
    @Test fun theTitleFollowsThePeriodMostAccountsUse() {
        assertEquals(30, Countdown.mainPeriod(listOf(30, 30, 60)))
        assertEquals(60, Countdown.mainPeriod(listOf(60, 60, 30)))
        assertEquals(60, Countdown.mainPeriod(listOf(60)))
    }

    @Test fun aTieGoesToTheShorterPeriodAndNoAccountsTo30() {
        assertEquals(30, Countdown.mainPeriod(listOf(60, 30)))
        assertEquals(30, Countdown.mainPeriod(emptyList()))
    }
}
