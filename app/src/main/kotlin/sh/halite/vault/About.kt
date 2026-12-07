package sh.halite.vault

/** Settings → About's version row: the app's version and build, then the core's version. */
object About {
    fun version(name: String = BuildConfig.VERSION_NAME, build: Int = BuildConfig.VERSION_CODE) =
        "Halite Vault $name ($build)"

    fun core(version: String = BuildConfig.CORE_VERSION) = "Core $version"

    /** What a long-press copies: both lines in one go (vault.md §8). */
    fun copied(version: String = version(), core: String = core()) = "$version · $core"
}
