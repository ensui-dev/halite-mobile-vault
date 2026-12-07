package sh.halite.vault

/**
 * Services named in a sentence (vault.md §6): up to three, then "and N more".
 * "GitHub", "GitHub and Proton", "GitHub, Proton and Mastodon", "GitHub, Proton, Mastodon and 2 more".
 */
fun serviceList(names: List<String>): String = when {
    names.size <= 1 -> names.firstOrNull().orEmpty()
    names.size <= 3 -> names.dropLast(1).joinToString(", ") + " and " + names.last()
    else -> names.take(3).joinToString(", ") + " and ${names.size - 3} more"
}
