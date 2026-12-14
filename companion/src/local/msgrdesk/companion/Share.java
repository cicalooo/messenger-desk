package local.msgrdesk.companion;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;

/** Shares the batch staged by Ctl into Messenger, once, then finishes. */
public class Share extends Activity {
    private static final String TAG = "msgrdesk";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            share();
        } catch (IOException | RuntimeException e) {
            Log.w(TAG, "share failed", e);
        }
        finish();
    }

    private void share() throws IOException {
        File staged = Ctl.staged(this);
        if (!staged.isFile()) {
            return; // nothing staged by shell: an outside launch does nothing
        }
        List<String> lines = Files.readAllLines(staged.toPath(), StandardCharsets.UTF_8);
        staged.delete(); // one use per stage
        if (lines.size() < 2) {
            return;
        }

        ArrayList<Uri> uris = new ArrayList<>();
        String type = null;
        for (String name : lines.get(1).split(",")) {
            if (Inbox.resolve(this, name) == null) {
                continue;
            }
            uris.add(Inbox.uri(name));
            type = commonType(type, Inbox.mimeOf(name));
        }
        if (uris.isEmpty()) {
            return;
        }

        Intent send = new Intent(uris.size() == 1 ? Intent.ACTION_SEND : Intent.ACTION_SEND_MULTIPLE);
        send.setType(type);
        if (uris.size() == 1) {
            send.putExtra(Intent.EXTRA_STREAM, uris.get(0));
        } else {
            send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris);
        }
        ClipData clip = ClipData.newRawUri("", uris.get(0));
        for (int i = 1; i < uris.size(); ++i) {
            clip.addItem(new ClipData.Item(uris.get(i)));
        }
        send.setClipData(clip);
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);

        // Validated by Ctl.stage: "pkg" or "pkg/cls"
        String target = lines.get(0);
        if (target.contains("/")) {
            send.setComponent(ComponentName.unflattenFromString(target));
        } else {
            send.setPackage(target);
        }
        try {
            startActivity(send);
        } catch (ActivityNotFoundException e) {
            Log.w(TAG, target + " cannot receive " + type, e);
        }
    }

    /** "image/png" + "image/jpeg" -> "image/*"; different top-level types -> "*\/*". */
    static String commonType(String a, String b) {
        if (a == null || a.equals(b)) {
            return b;
        }
        String top = a.substring(0, a.indexOf('/'));
        return b.startsWith(top + "/") ? top + "/*" : "*/*";
    }
}
