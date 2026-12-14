package local.msgrdesk.companion;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ComponentName;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.StrictMode;

import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

/**
 * Browser entry point (the companion is the phone's default browser): links opened
 * on the desktop session's virtual display go to the Linux browser, others to the
 * phone's real browser.
 */
public class Link extends Activity {

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        Uri uri = getIntent().getData();
        String scheme = uri == null ? null : uri.getScheme();
        if ("http".equalsIgnoreCase(scheme) || "https".equalsIgnoreCase(scheme)) {
            if (!sendToDesktop(uri.toString())) {
                openOnPhone(uri);
            }
        }
        finish();
    }

    /** True if the link was tapped in the desktop window and the Linux side took it. */
    private boolean sendToDesktop(String url) {
        try {
            // Written by Ctl "session": display id, port, token
            List<String> session = Files.readAllLines(
                    new File(getFilesDir(), Ctl.SESSION).toPath(), StandardCharsets.UTF_8);
            if (getDisplay().getDisplayId() != Integer.parseInt(session.get(0))) {
                return false; // tapped on the phone itself
            }
            // shortcut: localhost write on the UI thread (adb reverse answers at once,
            // worst case 2 s); move to a thread if it ever stalls
            StrictMode.setThreadPolicy(StrictMode.ThreadPolicy.LAX);
            try (Socket socket = new Socket()) {
                socket.connect(new InetSocketAddress("127.0.0.1", Integer.parseInt(session.get(1))), 500);
                socket.setSoTimeout(1500);
                OutputStream out = socket.getOutputStream();
                out.write((session.get(2) + " " + url + "\n").getBytes(StandardCharsets.UTF_8));
                out.flush();
                BufferedReader in = new BufferedReader(
                        new InputStreamReader(socket.getInputStream(), StandardCharsets.UTF_8));
                return "ok".equals(in.readLine());
            }
        } catch (IOException | RuntimeException e) {
            return false; // no session, or the desktop is gone
        }
    }

    private void openOnPhone(Uri uri) {
        Intent view = new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE);
        String browser = Ctl.readBrowser(this);
        if (browser != null) {
            try {
                startActivity(view.setPackage(browser));
                return;
            } catch (ActivityNotFoundException e) {
                // uninstalled since: ask instead
            }
        }
        Intent chooser = Intent.createChooser(new Intent(Intent.ACTION_VIEW, uri), null);
        chooser.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS,
                new ComponentName[] {new ComponentName(this, Link.class)});
        startActivity(chooser);
    }
}
