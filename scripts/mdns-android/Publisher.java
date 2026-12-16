package ci.lanaudio.mdns;

import android.app.Activity;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Bundle;
import android.util.Base64;
import android.util.Log;

import java.io.BufferedInputStream;
import java.io.EOFException;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;

/** Standalone CI fixture; never included in a release APK. */
public final class Publisher extends Activity {
    private static final String TAG = "LanAudioCiMdns";
    private ServerSocket server;
    private NsdManager nsd;
    private NsdManager.RegistrationListener registration;

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        try {
            server = new ServerSocket(0);
            final int advertisedPort = server.getLocalPort();
            nsd = getSystemService(NsdManager.class);
            NsdServiceInfo service = new NsdServiceInfo();
            service.setServiceName("LAN Audio CI " + server.getLocalPort());
            service.setServiceType("_lan-audio._tcp.");
            service.setPort(advertisedPort);
            service.setAttribute("version", "2");
            service.setAttribute("mode", "wifi");
            registration = new NsdManager.RegistrationListener() {
                public void onServiceRegistered(NsdServiceInfo info) {
                    // Android's registration acknowledgement can omit the SRV port.
                    // This only logs the listener port; the receiver still resolves DNS-SD.
                    Log.i(TAG, "ADVERTISED " + info.getServiceName() + " port=" + advertisedPort);
                }
                public void onRegistrationFailed(NsdServiceInfo info, int error) {
                    Log.e(TAG, "registration failed: " + error);
                }
                public void onServiceUnregistered(NsdServiceInfo info) {}
                public void onUnregistrationFailed(NsdServiceInfo info, int error) {}
            };
            nsd.registerService(service, NsdManager.PROTOCOL_DNS_SD, registration);
            new Thread(this::listen, "CI-websocket").start();
        } catch (Exception ex) {
            Log.e(TAG, "fixture startup failed", ex);
            finish();
        }
    }

    private void listen() {
        while (!server.isClosed()) try (Socket client = server.accept()) {
            client.setSoTimeout(10000);
            var in = new BufferedInputStream(client.getInputStream());
            var headers = new StringBuilder();
            while (headers.length() < 8192 && !headers.toString().endsWith("\r\n\r\n")) {
                headers.append((char) readByte(in));
            }
            String key = null;
            for (String header : headers.toString().split("\r\n")) {
                if (header.toLowerCase(Locale.ROOT).startsWith("sec-websocket-key:")) {
                    key = header.substring(header.indexOf(':') + 1).trim();
                }
            }
            if (key == null || !headers.toString().startsWith("GET / HTTP/1.1\r\n")) {
                throw new IllegalArgumentException("expected WebSocket upgrade");
            }
            var digest = MessageDigest.getInstance("SHA-1");
            String accept = Base64.encodeToString(digest.digest(
                (key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)),
                Base64.NO_WRAP);
            client.getOutputStream().write(("HTTP/1.1 101 Switching Protocols\r\n"
                + "Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept
                + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
            var hello = new org.json.JSONObject(readClientText(in));
            if (!"hello".equals(hello.optString("type"))
                || hello.optInt("protocol_version") != 2
                || hello.optInt("udp_port") <= 0) {
                throw new IllegalArgumentException("not the real LAN Audio v2 client hello");
            }
            Log.i(TAG, "AUTO_CONNECTED peer=" + client.getInetAddress().getHostAddress()
                + " advertised_port=" + server.getLocalPort());
            while (in.read() >= 0) {}
        } catch (Exception ex) {
            if (!server.isClosed()) Log.w(TAG, "fixture connection ended", ex);
        }
    }

    private static String readClientText(BufferedInputStream in) throws Exception {
        int opcode = readByte(in), marker = readByte(in);
        if (opcode != 0x81 || (marker & 0x80) == 0) {
            throw new IllegalArgumentException("expected masked text frame");
        }
        int len = marker & 0x7f;
        if (len == 126) len = (readByte(in) << 8) | readByte(in);
        if (len == 127 || len <= 0 || len > 8192) throw new IllegalArgumentException("bad frame length");
        var mask = new byte[4];
        for (int i = 0; i < 4; i++) mask[i] = (byte) readByte(in);
        var payload = new byte[len];
        for (int i = 0; i < len; i++) payload[i] = (byte) (readByte(in) ^ mask[i % 4]);
        return new String(payload, StandardCharsets.UTF_8);
    }

    private static int readByte(BufferedInputStream in) throws Exception {
        int b = in.read();
        if (b < 0) throw new EOFException();
        return b;
    }

    @Override public void onDestroy() {
        if (nsd != null && registration != null) {
            try { nsd.unregisterService(registration); } catch (IllegalArgumentException ignored) {}
        }
        if (server != null) {
            try { server.close(); } catch (java.io.IOException ignored) {}
        }
        super.onDestroy();
    }
}
