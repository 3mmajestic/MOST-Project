package pl.majestic.most

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import java.util.Locale

// The Flit tile in quick settings: one tap opens Flit with the list of files
// to choose from. Nothing is sent before a device is picked in the app.
@TargetApi(24)
class FlitTile : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        // A shortcut, not a switch: it never looks turned on.
        tile.state = Tile.STATE_INACTIVE
        tile.label = "Flit"
        if (Build.VERSION.SDK_INT >= 29) tile.subtitle = if (english()) "Send files" else "Wyślij pliki"
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        // The files of a locked phone stay behind its lock.
        if (isLocked) unlockAndRun { open() } else open()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun open() {
        val intent = Intent(this, MainActivity::class.java).setAction(PICK)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, REQUEST, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    // The language chosen in Flit (kept by the shared_preferences plugin).
    private fun english(): Boolean = runCatching {
        val saved = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        when (saved.getString("flutter.language", if (saved.getBoolean("flutter.onboarded", false)) "pl" else "auto")) {
            "en" -> true
            "pl" -> false
            else -> Locale.getDefault().language != "pl"
        }
    }.getOrDefault(false)

    companion object {
        const val PICK = "pl.majestic.most.PICK_FILES"
        private const val REQUEST = 45879
    }
}
