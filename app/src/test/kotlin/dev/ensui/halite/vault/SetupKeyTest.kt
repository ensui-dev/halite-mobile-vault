package dev.ensui.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SetupKeyTest {
    @Test fun spacesDashesAndCaseDontMatter() {
        assertEquals("JBSWY3DPEHPK3PXP", SetupKey.normalise("jbsw y3dp-ehpk 3pxp"))
        assertEquals("JBSWY3DPEHPK3PXP", SetupKey.normalise("JBSWY3DPEHPK3PXP=="))
    }

    @Test fun keysWithOtherCharactersAreRefused() {
        assertNull(SetupKey.normalise("JBSWY3DP1"))
        assertNull(SetupKey.normalise("   "))
        assertNull(SetupKey.link("GitHub", "me", "not a key!"))
    }

    @Test fun theLinkIsTheOneAQrCodeWouldHold() {
        assertEquals(
            "otpauth://totp/GitHub:me%40example.net?secret=JBSWY3DPEHPK3PXP&issuer=GitHub",
            SetupKey.link(" GitHub ", "me@example.net", "jbsw y3dp ehpk 3pxp"),
        )
        assertEquals("otpauth://totp/My%20Bank:me?secret=JBSWY3DPEHPK3PXP&issuer=My%20Bank", SetupKey.link("My Bank", "me", "JBSWY3DPEHPK3PXP"))
        assertEquals("no service: the account alone", "otpauth://totp/me?secret=JBSWY3DPEHPK3PXP", SetupKey.link("", "me", "JBSWY3DPEHPK3PXP"))
    }

    @Test fun moreOptionsAddOnlyWhatDiffersFromTheDefaults() {
        val key = "JBSWY3DPEHPK3PXP"
        assertEquals("6 digits, every 30 s, SHA-1", SetupKey.Options().summary)
        assertEquals(SetupKey.link("GitHub", "me", key), SetupKey.link("GitHub", "me", key, SetupKey.Options()))
        assertEquals(
            "otpauth://totp/GitHub:me?secret=$key&issuer=GitHub&digits=8&period=60&algorithm=SHA256",
            SetupKey.link("GitHub", "me", key, SetupKey.Options(8, 60, SetupKey.Algorithm.SHA256)),
        )
        assertEquals("8 digits, every 60 s, SHA-512", SetupKey.Options(8, 60, SetupKey.Algorithm.SHA512).summary)
    }
}
