package sh.halite.vault

import sh.halite.core.AccountInfo
import sh.halite.core.BackupNeed
import sh.halite.core.CodeInfo
import sh.halite.core.ScanResult
import sh.halite.core.Vault
import sh.halite.core.VaultStore

/**
 * What the app needs from the Rust core (halite-core-android), behind small interfaces so
 * the app's logic is tested without the native library. [CoreStore] and [CoreVault] are the
 * real ones.
 */
interface Store {
    fun exists(): Boolean
    fun wrappedKey(): ByteArray
    fun newDataKey(): ByteArray
    fun create(dataKey: ByteArray, wrappedKey: ByteArray): OpenVault
    fun open(dataKey: ByteArray): OpenVault

    /** Reads a backup (slow: Argon2id) and returns its account count, kept for [createRestored]. */
    fun readBackup(file: ByteArray, passphrase: ByteArray): Int
    fun createRestored(dataKey: ByteArray, wrappedKey: ByteArray): OpenVault

    /** Adds the read backup's accounts that [into] doesn't have yet (DM13). */
    fun mergeRestored(into: OpenVault): Merged

    /**
     * Opens a backup read-only (slow: Argon2id) and compares it with [against] by setup key
     * (vault.md §7a). Nothing is kept or changed.
     */
    fun checkBackup(file: ByteArray, passphrase: ByteArray, against: OpenVault): Checked
    fun delete()
}

/** What restoring from Settings did. */
data class Merged(val added: Int, val alreadyHere: Int) {
    /** "Added 2 accounts. 1 was already here." */
    fun sentence(): String {
        val accounts = { n: Int -> if (n == 1) "1 account" else "$n accounts" }
        return when {
            added == 0 && alreadyHere == 0 -> "This backup has no accounts."
            added == 0 && alreadyHere == 1 -> "That account was already here."
            added == 0 -> "All ${accounts(alreadyHere)} were already here."
            alreadyHere == 0 -> "Added ${accounts(added)}."
            else -> "Added ${accounts(added)}. $alreadyHere ${if (alreadyHere == 1) "was" else "were"} already here."
        }
    }
}

/**
 * What checking a backup found (vault.md §7a): it opened; the accounts in it and on the phone,
 * and how many of the phone's it lacks.
 */
data class Checked(val inBackup: Int, val onPhone: Int, val missing: Int) {
    val title get() = "This backup opens with that passphrase."

    /** "It has all 12 accounts on this phone." / "3 accounts on this phone aren't in it." */
    val detail get() = when {
        inBackup == 0 && onPhone == 0 -> "This backup has no accounts."
        inBackup == 0 && onPhone == 1 -> "This backup has no accounts. The account on this phone isn't in it."
        inBackup == 0 -> "This backup has no accounts. The $onPhone accounts on this phone aren't in it."
        onPhone == 0 -> "It has ${if (inBackup == 1) "1 account" else "$inBackup accounts"}. There are none on this phone to compare with."
        missing == 1 -> "1 account on this phone isn't in it."
        missing > 1 -> "$missing accounts on this phone aren't in it."
        onPhone == 1 -> "It has the account on this phone."
        else -> "It has all $onPhone accounts on this phone."
    }
}

/** How a backup left the app (vault.md section 6, states). */
sealed interface BackupOutcome {
    val title: String
    val detail: String

    /** Saved to a file the person chose. */
    data class Saved(val file: String, val accounts: Int) : BackupOutcome {
        override val title get() = "Backup saved"
        override val detail get() = "$file, ${if (accounts == 1) "1 account" else "$accounts accounts"}."
    }

    /** Handed to the share sheet: where it went can't be known. */
    data object Shared : BackupOutcome {
        override val title get() = "Backup handed to Share"
        override val detail get() = "Check it arrived where you sent it: Halite Vault can't tell."
    }
}

/** An unlocked vault. */
interface OpenVault {
    fun accounts(query: String): List<AccountInfo>
    fun codes(unixTime: Long): List<CodeInfo>
    fun addLink(link: ByteArray): Long
    /** A camera frame's brightness plane: a setup code found and added, another QR code, or none. */
    fun scanFrame(luma: ByteArray, width: Int, height: Int, rowStride: Int): Scan
    fun edit(id: Long, issuer: String, account: String)

    /** The optional Website (DM26); "" clears it. The core checks and shortens it. */
    fun setWebsite(id: Long, website: String)
    fun remove(id: Long)
    fun backupNeed(): BackupNeed
    fun backup(passphrase: ByteArray): ByteArray
    fun backupDone()
    fun lock()
}

class CoreStore(dir: String) : Store {
    private val store = VaultStore(dir)
    private var restored: sh.halite.core.BackupContents? = null

    override fun exists() = store.exists()
    override fun wrappedKey() = store.wrappedKey()
    override fun newDataKey() = sh.halite.core.newDataKey()
    override fun create(dataKey: ByteArray, wrappedKey: ByteArray): OpenVault = CoreVault(store.create(dataKey, wrappedKey))
    override fun open(dataKey: ByteArray): OpenVault = CoreVault(store.open(dataKey))

    override fun readBackup(file: ByteArray, passphrase: ByteArray): Int {
        val contents = sh.halite.core.openBackup(file, passphrase)
        restored = contents
        return contents.count().toInt()
    }

    override fun createRestored(dataKey: ByteArray, wrappedKey: ByteArray): OpenVault {
        val contents = restored ?: error("No backup was read.")
        restored = null
        return CoreVault(store.createRestored(dataKey, wrappedKey, contents))
    }

    override fun mergeRestored(into: OpenVault): Merged {
        val contents = restored ?: error("No backup was read.")
        // The core keeps the backup if the merge fails, so it can be retried.
        val r = (into as CoreVault).vault.mergeBackup(contents)
        restored = null
        return Merged(r.added.toInt(), r.alreadyHere.toInt())
    }

    override fun checkBackup(file: ByteArray, passphrase: ByteArray, against: OpenVault): Checked =
        sh.halite.core.openBackup(file, passphrase).use { contents ->
            val r = (against as CoreVault).vault.checkBackup(contents)
            Checked(inBackup = r.inBackup.toInt(), onPhone = r.onPhone.toInt(), missing = r.missing.size)
        }

    override fun delete() = store.delete()
}

class CoreVault(internal val vault: Vault) : OpenVault {
    override fun accounts(query: String) = vault.accounts(query)
    override fun codes(unixTime: Long) = vault.codes(unixTime.toULong())
    override fun addLink(link: ByteArray) = vault.addLink(link).toLong()
    override fun scanFrame(luma: ByteArray, width: Int, height: Int, rowStride: Int): Scan =
        when (val r = vault.scanFrame(luma, width.toUInt(), height.toUInt(), rowStride.toUInt())) {
            is ScanResult.Added -> Scan.Added(r.id.toLong())
            is ScanResult.NotASetupCode -> Scan.NotASetupCode
            is ScanResult.Nothing -> Scan.Nothing
        }
    override fun edit(id: Long, issuer: String, account: String) = vault.edit(id.toULong(), issuer, account)
    override fun setWebsite(id: Long, website: String) = vault.setWebsite(id.toULong(), website)
    override fun remove(id: Long) = vault.remove(id.toULong())
    override fun backupNeed() = vault.backupNeed()
    override fun backup(passphrase: ByteArray) = vault.backup(passphrase)
    override fun backupDone() = vault.backupDone()
    override fun lock() {
        vault.lock()
        vault.close()
    }
}
