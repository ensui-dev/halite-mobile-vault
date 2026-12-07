package sh.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Test

class ServiceListTest {
    @Test fun upToThreeNamesThenHowManyMore() {
        assertEquals("GitHub", serviceList(listOf("GitHub")))
        assertEquals("GitHub and Proton", serviceList(listOf("GitHub", "Proton")))
        assertEquals("GitHub, Proton and Mastodon", serviceList(listOf("GitHub", "Proton", "Mastodon")))
        assertEquals("GitHub, Proton, Mastodon and 2 more", serviceList(listOf("GitHub", "Proton", "Mastodon", "Forge", "Codeberg")))
    }
}
