package io.github.mfirmansyahidris.gubox;

import java.io.UnsupportedEncodingException;
import java.net.URI;
import java.net.URLDecoder;
import java.util.ArrayList;
import java.util.List;

/** What the QR code on the Mac says: gubox://pair?k=key&p=port&a=addresses&m=meeting place. */
final class Pair {
    final String link;
    final byte[] key;
    final int port;
    final List<String> addresses = new ArrayList<>();
    final String meeting;

    private Pair(String link, byte[] key, int port, String meeting) {
        this.link = link;
        this.key = key;
        this.port = port;
        this.meeting = meeting;
    }

    /** Null for any other code. */
    static Pair read(String link) {
        if (link == null || !link.startsWith("gubox://pair?")) return null;
        String key = null, port = null, addresses = "", meeting = "";
        try {
            for (String part : URI.create(link).getRawQuery().split("&")) {
                int at = part.indexOf('=');
                if (at < 0) continue;
                String value = URLDecoder.decode(part.substring(at + 1), "UTF-8");
                switch (part.substring(0, at)) {
                    case "k": key = value; break;
                    case "p": port = value; break;
                    case "a": addresses = value; break;
                    case "m": meeting = value; break;
                }
            }
            byte[] bytes = Packet.bytes(key);
            int number = port == null ? 0 : Integer.parseInt(port);
            if (bytes == null || bytes.length != 32 || number < 1 || number > 65535) return null;
            Pair pair = new Pair(link, bytes, number, meeting.startsWith("https://") || meeting.startsWith("http://127.0.0.1") ? meeting : "");
            for (String address : addresses.split(",")) if (address.matches("[0-9.]{7,15}")) pair.addresses.add(address);
            return pair;
        } catch (IllegalArgumentException | UnsupportedEncodingException e) {
            return null;
        }
    }
}
