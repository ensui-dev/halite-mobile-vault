package sh.halite.vault

/**
 * What the backup screen says when the file couldn't be written (vault.md §6). Two reasons are
 * named, only when the system reports exactly that; anything else gets the general sentence,
 * never the system's text (§2's rule).
 */
object BackupSaveFailure {
    const val GENERAL = "Couldn't save the backup. Try again, or choose another place."
    const val NO_SPACE = "Couldn't save the backup: there isn't enough space there. Free some space, or choose another place."
    const val NO_PERMISSION = "Couldn't save the backup: Halite Vault can't save to that place. Choose another place."

    // Linux's errno values (bionic's OsConstants hold the same numbers).
    private const val EPERM = 1
    private const val EACCES = 13
    private const val ENOSPC = 28
    private const val EDQUOT = 122

    /**
     * The sentence for [e] (null: the place gave no stream to write to). [errno] reads an
     * exception's errno, if it carries one (android.system.ErrnoException on a phone).
     */
    fun sentence(e: Throwable?, errno: (Throwable) -> Int? = ::androidErrno): String {
        val chain = generateSequence(e) { it.cause }.take(8).toList()
        val codes = chain.mapNotNull(errno)
        return when {
            codes.any { it == ENOSPC || it == EDQUOT } -> NO_SPACE
            chain.any { it is SecurityException } || codes.any { it == EACCES || it == EPERM } -> NO_PERMISSION
            else -> GENERAL
        }
    }

    private fun androidErrno(e: Throwable): Int? = (e as? android.system.ErrnoException)?.errno
}
