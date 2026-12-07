package sh.halite.vault

import org.junit.Assert.assertEquals
import org.junit.Test

class AboutTest {
    @Test fun versionAndCoreLines() {
        assertEquals("Halite Vault 0.2.0 (2)", About.version("0.2.0", 2))
        assertEquals("Core 0.3.4", About.core("0.3.4"))
    }

    @Test fun theBuildCarriesTheRootVersionFileAndTheCore() {
        val file = generateSequence(java.io.File("").absoluteFile) { it.parentFile }
            .map { java.io.File(it, "VERSION") }.first { it.isFile }
        val keys = file.readLines().mapNotNull { line ->
            line.split("=").takeIf { it.size == 2 }?.let { (k, v) -> k.trim() to v.trim() }
        }.toMap()
        assertEquals(keys["MARKETING_VERSION"], BuildConfig.VERSION_NAME)
        assertEquals(keys["CURRENT_PROJECT_VERSION"]?.toInt(), BuildConfig.VERSION_CODE)
        assertEquals(Regex("""\d+\.\d+\.\d+.*""").matches(BuildConfig.CORE_VERSION), true)
    }
}
