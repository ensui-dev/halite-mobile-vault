package sh.halite.vault

import sh.halite.core.CoreException

/**
 * The damaged-copy hint on Restore (vault.md §7): a wrong passphrase and a damaged file fail the
 * same check, so from the second "That passphrase doesn't open this backup." on the same chosen
 * file, a detail line suggests another copy. Recognised by the error's kind, not its words.
 */
class RestoreHint {
    private var wrongOnThisFile = 0

    /** Another file was chosen: its count starts again. */
    fun fileChosen() {
        wrongOnThisFile = 0
    }

    /** A restore attempt failed with [e]; returns whether the hint shows under its sentence. */
    fun failed(e: Throwable): Boolean {
        if (e is CoreException.WrongPassphrase) wrongOnThisFile++
        return e is CoreException.WrongPassphrase && wrongOnThisFile >= 2
    }

    companion object {
        const val SENTENCE = "If you're sure of the passphrase, this copy may be damaged. Try another copy of the backup."
    }
}
