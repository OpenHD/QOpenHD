package org.openhd;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** Publishes a log export in Downloads on Android's scoped-storage releases. */
public final class SupportLogDownload {
    private SupportLogDownload() {}

    public static boolean save(Context context, String filename, String log) {
        if (context == null || Build.VERSION.SDK_INT < 29) return false;
        ContentResolver resolver = context.getContentResolver();
        ContentValues metadata = new ContentValues();
        metadata.put(MediaStore.Downloads.DISPLAY_NAME, filename);
        metadata.put(MediaStore.Downloads.MIME_TYPE, "text/plain");
        metadata.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        metadata.put(MediaStore.Downloads.IS_PENDING, 1);
        Uri entry = null;
        try {
            entry = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, metadata);
            if (entry == null) return false;
            try (OutputStream output = resolver.openOutputStream(entry)) {
                if (output == null) throw new IllegalStateException("Downloads is unavailable");
                output.write(log.getBytes(StandardCharsets.UTF_8));
            }
            metadata.clear();
            metadata.put(MediaStore.Downloads.IS_PENDING, 0);
            if (resolver.update(entry, metadata, null, null) > 0) return true;
        } catch (Exception ignored) {
            // Report failures in QOpenHD without logging support data.
        }
        if (entry != null) {
            try { resolver.delete(entry, null, null); } catch (Exception ignored) {}
        }
        return false;
    }
}
