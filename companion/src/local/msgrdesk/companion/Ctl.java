package local.msgrdesk.companion;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;

/**
 * Commands from `adb shell content call --uri content://local.msgrdesk.companion.ctl`:
 *   --method init [--extra browser:s:<pkg>]                   empty the inbox; remember the
 *                                                             phone browser Link falls back to
 *   --method session --arg <display id> --extra port:i:<port> --extra token:s:<token>
 *                                                             desktop session for Link
 *   --method clip --arg <inbox name> --extra mime:s:<mime>   image clip on the device clipboard
 *   --method stage --arg <name>,<name>... --extra target:s:<pkg or pkg/cls>   batch for Share
 */
public class Ctl extends ContentProvider {
    static final String SESSION = "session";
    private static final String BROWSER = "browser";
    private static final long MAX_AGE_MS = 24 * 3600 * 1000L;
    private static final String PACKAGE = "[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+";
    private static final Pattern TARGET = Pattern.compile(PACKAGE + "(/[A-Za-z0-9_.$]+)?");
    private static final Pattern TOKEN = Pattern.compile("[A-Za-z0-9]{16,128}");

    static File staged(Context context) {
        return new File(context.getFilesDir(), "staged");
    }

    /** The phone browser recorded by init, or null. */
    static String readBrowser(Context context) {
        try {
            String browser = new String(java.nio.file.Files.readAllBytes(
                    new File(context.getFilesDir(), BROWSER).toPath()), StandardCharsets.UTF_8);
            return browser.matches(PACKAGE) ? browser : null;
        } catch (IOException e) {
            return null;
        }
    }

    private void write(String name, String content) {
        try (FileOutputStream out = new FileOutputStream(new File(getContext().getFilesDir(), name))) {
            out.write(content.getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    @Override
    public Bundle call(String method, String arg, Bundle extras) {
        // Exported provider: the trust boundary is the caller uid
        if (Binder.getCallingUid() != Process.SHELL_UID) {
            throw new SecurityException("shell only");
        }
        prune(MAX_AGE_MS); // also creates the inbox dir with the right owner
        switch (method) {
            case "init": {
                prune(0);
                String browser = extras == null ? null : extras.getString("browser");
                if (browser != null && browser.matches(PACKAGE)
                        && !browser.equals(getContext().getPackageName())) {
                    write(BROWSER, browser);
                }
                return null;
            }
            case "session": {
                int display = Integer.parseInt(arg);
                int port = extras == null ? 0 : extras.getInt("port");
                String token = extras == null ? null : extras.getString("token");
                if (port < 1 || port > 65535 || token == null || !TOKEN.matcher(token).matches()) {
                    throw new IllegalArgumentException("session needs port and token");
                }
                write(SESSION, display + "\n" + port + "\n" + token + "\n");
                return null;
            }
            case "clip":
                clip(arg, extras == null ? null : extras.getString("mime"));
                return null;
            case "stage":
                stage(arg, extras == null ? null : extras.getString("target"));
                return null;
            default:
                throw new IllegalArgumentException("unknown method: " + method);
        }
    }

    private void clip(String name, String mime) {
        if (Inbox.resolve(getContext(), name) == null) {
            throw new IllegalArgumentException("not in inbox: " + name);
        }
        if (mime == null || !mime.startsWith("image/")) {
            mime = Inbox.mimeOf(name);
        }
        ClipData clip = new ClipData("image", new String[] {mime}, new ClipData.Item(Inbox.uri(name)));
        getContext().getSystemService(ClipboardManager.class).setPrimaryClip(clip);
    }

    private void stage(String names, String target) {
        if (names == null || names.isEmpty()) {
            throw new IllegalArgumentException("no names");
        }
        for (String name : names.split(",")) {
            if (Inbox.resolve(getContext(), name) == null) {
                throw new IllegalArgumentException("not in inbox: " + name);
            }
        }
        if (target == null || !TARGET.matcher(target).matches()) {
            throw new IllegalArgumentException("target must be a package or package/class: " + target);
        }
        // Line 1: target app (or one activity of it), line 2: names
        write(staged(getContext()).getName(), target + "\n" + names + "\n");
    }

    private void prune(long maxAgeMs) {
        File[] files = Inbox.inbox(getContext()).listFiles();
        long cutoff = System.currentTimeMillis() - maxAgeMs;
        for (File file : files == null ? new File[0] : files) {
            if (file.lastModified() < cutoff) {
                file.delete();
            }
        }
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] args, String sort) {
        return null;
    }

    @Override
    public String getType(Uri uri) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(Uri uri, String selection, String[] args) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] args) {
        throw new UnsupportedOperationException();
    }
}
