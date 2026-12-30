package io.github.mfirmansyahidris.gubox;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;

/**
 * The screen's video on its way to the Mac, as IncomingFiles.swift reads it. On a slow network
 * it asks for less, and rather leaves pictures out than showing them late. Nothing here needs Android.
 */
final class ScreenFeed implements Sender.Feed {
    interface Encoder {
        /** The Mac is there. */
        void begin();
        void setRate(int bits);
        /** A picture that doesn't build on earlier ones. */
        void askForKey();
    }

    /** What each piece is, in its first byte. */
    static final byte NOTHING = 0, SETUP = 1, PICTURE = 2, KEY = 3;
    static final int FIRST_RATE = 4_000_000;
    private static final int LOWEST_RATE = 400_000, HIGHEST_RATE = 8_000_000;
    /** The Mac takes no larger pieces. */
    private static final int LARGEST = (1 << 20) - 1;

    private static final class Item {
        final ByteBuffer bytes;
        final long at = now();
        final boolean isSetup;
        Item(byte kind, ByteBuffer body) {
            isSetup = kind == SETUP;
            bytes = ByteBuffer.allocate(5 + body.remaining()).putInt(1 + body.remaining()).put(kind).put(body);
            bytes.flip();
        }
    }

    private final Encoder encoder;
    private final ArrayDeque<Item> waiting = new ArrayDeque<>();
    private Runnable wake = () -> {};
    private ByteBuffer rest;
    private boolean isEnded, isClosed, needsKey;
    private int rate = FIRST_RATE;
    private long ratedAt = now(), askedAt, sentAt = now();

    ScreenFeed(String name, Encoder encoder) {
        this.encoder = encoder;
        byte[] told = ("{\"name\":" + Sender.quoted(name) + ",\"kind\":\"screen\"}").getBytes(StandardCharsets.UTF_8);
        rest = ByteBuffer.allocate(4 + told.length).putInt(told.length).put(told);
        rest.flip();
    }

    synchronized int rate() { return rate; }

    /** From the encoder. */
    synchronized void put(byte kind, ByteBuffer body) {
        if (isEnded) return;
        if (kind == SETUP) waiting.clear();
        if (kind == KEY) needsKey = false;
        if (kind == PICTURE && needsKey) return;
        if (body.remaining() >= LARGEST) { needsKey = true; return; }
        waiting.add(new Item(kind, body));
        wake.run();
    }

    synchronized void end() {
        isEnded = true;
        waiting.clear();
        wake.run();
    }

    @Override public void start(Runnable wake) {
        synchronized (this) { this.wake = wake; }
        encoder.begin();
    }

    @Override public synchronized byte[] next() {
        ByteBuffer part = ByteBuffer.allocate(Sender.PART);
        while (part.hasRemaining()) {
            if (!rest.hasRemaining()) {
                Item item = waiting.poll();
                if (item != null) {
                    rest = item.bytes;
                } else if (isEnded) {
                    if (isClosed) break;
                    isClosed = true;
                    // The end of the video, then of the session.
                    rest = ByteBuffer.allocate(8);
                } else if (part.position() == 0 && now() - sentAt >= 1000) {
                    // Shows both sides that the other is there while nothing on the screen moves.
                    rest = new Item(NOTHING, ByteBuffer.allocate(0)).bytes;
                } else {
                    break;
                }
            }
            int count = Math.min(rest.remaining(), part.remaining());
            part.put(rest.array(), rest.position(), count);
            rest.position(rest.position() + count);
        }
        if (part.position() == 0) return isClosed ? null : LATER;
        sentAt = now();
        return java.util.Arrays.copyOf(part.array(), part.position());
    }

    @Override public void lag(long time) {
        int newRate = 0;
        boolean asks = false;
        synchronized (this) {
            Item first = waiting.peek();
            long late = first == null ? time : Math.max(time, now() - first.at), now = now();
            if (late > 1000 && !needsKey) {
                needsKey = true;
                waiting.removeIf(item -> !item.isSetup);
            }
            // Once what is under way has arrived. Again if none comes.
            if (needsKey && late < 200 && now - askedAt > 500) {
                askedAt = now;
                asks = true;
            }
            if (late > 400 && rate > LOWEST_RATE && now - ratedAt > 700) {
                newRate = Math.max(LOWEST_RATE, rate * 7 / 10);
            } else if (late < 200 && rate < HIGHEST_RATE && now - ratedAt > 3000) {
                newRate = Math.min(HIGHEST_RATE, rate * 12 / 10);
            }
            if (newRate > 0) { rate = newRate; ratedAt = now; }
        }
        if (newRate > 0) encoder.setRate(newRate);
        if (asks) encoder.askForKey();
    }

    private static long now() { return System.nanoTime() / 1_000_000; }
}
