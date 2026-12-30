package io.github.mfirmansyahidris.gubox;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** One packet between this app and guBOX on the Mac. LinkCrypto.swift is its other half. */
final class Packet {
    static final byte HELLO = 1, KNOCK = 2, WELCOME = 3, DATA = 4, ACK = 5, ASK = 6, PIECE = 7;
    static final int HEADER = 25, TAG = 16;

    /** Making one takes longer than using it. */
    private static final ThreadLocal<Cipher> CIPHER = ThreadLocal.withInitial(() -> {
        try {
            return Cipher.getInstance("AES/GCM/NoPadding");
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    });

    private Packet() {}

    static byte[] make(byte kind, byte[] session, long number, byte[] body, int size, SecretKeySpec key) throws GeneralSecurityException {
        byte[] packet = new byte[HEADER + size + TAG];
        ByteBuffer.wrap(packet).put(kind).put(session).putLong(number);
        Cipher cipher = cipher(Cipher.ENCRYPT_MODE, packet, key);
        cipher.doFinal(body, 0, size, packet, HEADER);
        return packet;
    }

    /** Null for anything that isn't from the Mac, for this session. */
    static byte[] open(byte[] packet, int size, byte[] session, SecretKeySpec key) {
        if (size < HEADER + TAG || !Arrays.equals(Arrays.copyOfRange(packet, 1, 17), session)) return null;
        try {
            return cipher(Cipher.DECRYPT_MODE, packet, key).doFinal(packet, HEADER, size - HEADER);
        } catch (GeneralSecurityException e) {
            return null;
        }
    }

    private static Cipher cipher(int mode, byte[] packet, SecretKeySpec key) throws GeneralSecurityException {
        byte[] nonce = new byte[12];
        nonce[3] = packet[0];
        System.arraycopy(packet, 17, nonce, 4, 8);
        Cipher cipher = CIPHER.get();
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        cipher.updateAAD(packet, 0, HEADER);
        return cipher;
    }

    /** HKDF with SHA-256, 32 bytes. */
    static byte[] derive(byte[] key, byte[] salt, String use) throws GeneralSecurityException {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(salt.length == 0 ? new byte[32] : salt, "HmacSHA256"));
        byte[] middle = mac.doFinal(key);
        mac.init(new SecretKeySpec(middle, "HmacSHA256"));
        mac.update(use.getBytes(StandardCharsets.UTF_8));
        return mac.doFinal(new byte[] {1});
    }

    static SecretKeySpec key(byte[] pair, byte[] salt, String use) throws GeneralSecurityException {
        return new SecretKeySpec(derive(pair, salt, use), "AES");
    }

    static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder();
        for (byte b : bytes) text.append(String.format("%02x", b));
        return text.toString();
    }

    static byte[] bytes(String hex) {
        if (hex == null || hex.length() % 2 != 0) return null;
        byte[] bytes = new byte[hex.length() / 2];
        try {
            for (int i = 0; i < bytes.length; i++) bytes[i] = (byte) Integer.parseInt(hex.substring(i * 2, i * 2 + 2), 16);
        } catch (NumberFormatException e) {
            return null;
        }
        return bytes;
    }
}
