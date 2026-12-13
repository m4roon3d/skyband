package io.github.m4roon3d.skyband

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Automatic backups: a folder the user picked once (kept with a persistable permission, so it survives
 * restarts), and a small secret store sealed by an Android Keystore key that never leaves the phone.
 * The secret file is left out of Android's own cloud backup (res/xml/backup_rules.xml), because the
 * Keystore key can't follow it to another phone.
 */
object AutoBackupFolder {
    private const val SECRETS = "skyband_secrets"
    private const val KEY_ALIAS = "skyband_secrets_key"
    private const val MAX_READ = 8 * 1024 * 1024

    // ------------------------------------------------------------------ folder

    fun takePermission(ctx: Context, tree: Uri) {
        ctx.contentResolver.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
    }

    fun release(ctx: Context, tree: Uri) {
        try {
            ctx.contentResolver.releasePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        } catch (e: Exception) { /* already gone */ }
    }

    private fun folderDoc(tree: Uri): Uri = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    fun displayName(ctx: Context, tree: Uri): String = try {
        ctx.contentResolver.query(folderDoc(tree), arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        } ?: "Backup folder"
    } catch (e: Exception) {
        "Backup folder"
    }

    /** True while skyband still holds write access and the folder can be listed. */
    fun available(ctx: Context, tree: Uri): Boolean {
        val held = ctx.contentResolver.persistedUriPermissions.any { it.uri == tree && it.isWritePermission }
        if (!held) return false
        return try {
            children(ctx, tree)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun children(ctx: Context, tree: Uri): List<Pair<String, Uri>> {
        val kids = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val out = mutableListOf<Pair<String, Uri>>()
        val cols = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        ctx.contentResolver.query(kids, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0) ?: continue
                val name = c.getString(1) ?: continue
                out.add(name to DocumentsContract.buildDocumentUriUsingTree(tree, id))
            }
        } ?: throw IllegalStateException("Couldn't open the backup folder")
        return out
    }

    fun list(ctx: Context, tree: Uri): List<String> = children(ctx, tree).map { it.first }

    /** Writes [name] in the folder, replacing a file of that name if there is one. */
    fun write(ctx: Context, tree: Uri, name: String, bytes: ByteArray) {
        val doc = children(ctx, tree).firstOrNull { it.first == name }?.second
            ?: DocumentsContract.createDocument(ctx.contentResolver, folderDoc(tree), "application/octet-stream", name)
            ?: throw IllegalStateException("Couldn't create $name")
        ctx.contentResolver.openOutputStream(doc, "wt")?.use { it.write(bytes) }
            ?: throw IllegalStateException("Couldn't write $name")
    }

    fun read(ctx: Context, tree: Uri, name: String): ByteArray? {
        val doc = children(ctx, tree).firstOrNull { it.first == name }?.second ?: return null
        return ctx.contentResolver.openInputStream(doc)?.use { input ->
            val out = java.io.ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                total += n
                if (total > MAX_READ) throw IllegalStateException("That file is too big to be a skyband backup")
                out.write(buf, 0, n)
            }
            out.toByteArray()
        }
    }

    fun delete(ctx: Context, tree: Uri, name: String) {
        val doc = children(ctx, tree).firstOrNull { it.first == name }?.second ?: return
        DocumentsContract.deleteDocument(ctx.contentResolver, doc)
    }

    // ------------------------------------------------------------------ secrets

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    fun putSecret(ctx: Context, name: String, value: String?) {
        val prefs = ctx.getSharedPreferences(SECRETS, Context.MODE_PRIVATE)
        if (value == null) {
            prefs.edit().remove(name).apply()
            return
        }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val ct = c.doFinal(value.toByteArray(Charsets.UTF_8))
        val sealed = Base64.encodeToString(c.iv, Base64.NO_WRAP) + ":" + Base64.encodeToString(ct, Base64.NO_WRAP)
        prefs.edit().putString(name, sealed).apply()
    }

    fun getSecret(ctx: Context, name: String): String? {
        val sealed = ctx.getSharedPreferences(SECRETS, Context.MODE_PRIVATE).getString(name, null) ?: return null
        return try {
            val (iv, ct) = sealed.split(":", limit = 2).map { Base64.decode(it, Base64.NO_WRAP) }
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
            String(c.doFinal(ct), Charsets.UTF_8)
        } catch (e: Exception) {
            null
        }
    }
}
