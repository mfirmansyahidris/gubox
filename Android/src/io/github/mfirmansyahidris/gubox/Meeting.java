package io.github.mfirmansyahidris.gubox;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** Leaves this phone's addresses for the Mac, and reads the Mac's. LinkMeeting.swift is its other half. */
final class Meeting {
    private final String room;
    private final SecretKeySpec key;
    private final String session;

    Meeting(Pair pair, byte[] session) throws GeneralSecurityException {
        room = pair.meeting.replaceAll("/+$", "") + "/m/" + Packet.hex(Packet.derive(pair.key, new byte[0], "guBOX room"));
        key = Packet.key(pair.key, new byte[0], "guBOX meeting");
        this.session = Packet.hex(session);
    }

    void call(List<String> addresses) throws IOException, GeneralSecurityException {
        StringBuilder text = new StringBuilder("{\"s\":\"" + session + "\",\"a\":[");
        for (int i = 0; i < addresses.size(); i++) text.append(i == 0 ? "\"" : ",\"").append(addresses.get(i)).append('"');
        byte[] nonce = new byte[12];
        new SecureRandom().nextBytes(nonce);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(128, nonce));
        byte[] sealed = cipher.doFinal(text.append("]}").toString().getBytes(StandardCharsets.UTF_8));
        byte[] all = Arrays.copyOf(nonce, 12 + sealed.length);
        System.arraycopy(sealed, 0, all, 12, sealed.length);
        ask("PUT", "call", "\"" + Base64.getEncoder().encodeToString(all) + "\"");
    }

    /** Empty until the Mac answered this call. */
    List<String> answer() throws IOException {
        List<String> found = new ArrayList<>();
        String text = ask("GET", "answer", null).trim();
        if (text.length() < 40 || text.charAt(0) != '"') return found;
        try {
            // JSON may write "/" as "\/".
            byte[] all = Base64.getDecoder().decode(text.substring(1, text.length() - 1).replace("\\", ""));
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, all, 0, 12));
            String call = new String(cipher.doFinal(all, 12, all.length - 12), StandardCharsets.UTF_8);
            if (!call.contains("\"" + session + "\"")) return found;
            Matcher address = Pattern.compile("\"([0-9.]{7,15}:[0-9]{1,5})\"").matcher(call);
            while (address.find()) found.add(address.group(1));
        } catch (GeneralSecurityException | IllegalArgumentException e) {
            // Not from the Mac.
        }
        return found;
    }

    /** Leaves nothing behind. */
    void clear() {
        try {
            ask("DELETE", "call", null);
            ask("DELETE", "answer", null);
        } catch (IOException e) {
            // The next call replaces it.
        }
    }

    private String ask(String method, String what, String body) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(room + "/" + what + ".json").openConnection();
        try {
            connection.setConnectTimeout(6000);
            connection.setReadTimeout(6000);
            connection.setRequestMethod(method);
            if (body != null) {
                connection.setDoOutput(true);
                connection.getOutputStream().write(body.getBytes(StandardCharsets.UTF_8));
            }
            if (connection.getResponseCode() / 100 != 2) throw new IOException("HTTP " + connection.getResponseCode());
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] part = new byte[4096];
                for (int n; (n = in.read(part)) > 0 && all.size() < 65536; ) all.write(part, 0, n);
            }
            return all.toString("UTF-8");
        } finally {
            connection.disconnect();
        }
    }
}
