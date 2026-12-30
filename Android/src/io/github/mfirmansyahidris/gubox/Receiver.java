package io.github.mfirmansyahidris.gubox;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;
import java.util.List;

/** Takes what waits on the Mac, for as long as this app is open. LinkShelf.swift is its other half. */
final class Receiver implements Sender.Job {
    static final class Thing {
        long id;
        String name;
        long size;
        boolean isText;
    }

    interface Taker {
        /** The Mac is there. */
        void found(String macName);
        /** What it has for this phone, without what this phone took already. */
        List<Thing> read(byte[] list) throws IOException;
        /** Whether this phone has it, and only the Mac doesn't know yet. */
        boolean has(Thing thing);
        /** Before the first of them. */
        void begin(List<Thing> things) throws IOException;
        OutputStream open(Thing thing) throws IOException;
        /** Bytes of this thing. */
        void progress(long bytes);
        void took(Thing thing) throws IOException;
        /** The Mac has it no more. */
        void gone(Thing thing);
        /** After the last of them. */
        void end();
        /** Waits for more. */
        boolean isOpen();
    }

    private static final int PIECE = 1100, MOST = 16, WINDOW = Sender.WINDOW;
    private static final byte WHAT = 0, PIECES = 1, HAVE = 2, GONE = 3;

    private static final class Part {
        int number;
        long askedAt;
        boolean isLost;
        byte[] bytes;
    }

    private final Taker taker;
    private Sender link;
    private final long start = Sender.now();
    private long heard;

    Receiver(Taker taker) { this.taker = taker; }

    @Override public void run(Sender link) throws IOException, GeneralSecurityException {
        this.link = link;
        heard = Sender.now();
        taker.found(link.macName);
        int have = 0;
        long askedAt = 0;
        boolean isWaiting = false;
        while (taker.isOpen()) {
            // Often enough for the Mac to know that this phone is there.
            if (Sender.now() - askedAt >= (isWaiting ? 300 : 2000)) {
                link.ask(new byte[] {WHAT}, 1);
                askedAt = Sender.now();
                isWaiting = true;
            }
            for (ByteBuffer answer; (answer = next(200)) != null; ) {
                if (answer.get() != WHAT || answer.remaining() < 8) continue;
                isWaiting = false;
                int revision = answer.getInt(), size = answer.getInt();
                if (revision == have) continue;
                ByteArrayOutputStream list = new ByteArrayOutputStream();
                if (!fetch(revision & 0xFFFFFFFFL, size, list, false)) continue;
                have = revision;
                take(taker.read(list.toByteArray()));
                // What came may have changed the list.
                askedAt = 0;
            }
        }
    }

    private void take(List<Thing> things) throws IOException, GeneralSecurityException {
        for (Thing thing : things) if (taker.has(thing)) tell(thing);
        things.removeIf(taker::has);
        if (things.isEmpty()) return;
        taker.begin(things);
        for (Thing thing : things) {
            boolean isWhole;
            try (OutputStream out = taker.open(thing)) {
                isWhole = fetch(thing.id, thing.size, out, true);
            }
            if (isWhole) {
                taker.took(thing);
                tell(thing);
            } else {
                taker.gone(thing);
            }
        }
        taker.end();
    }

    /** So that it leaves the Mac's list. If no answer comes it is told again next time. */
    private void tell(Thing thing) throws IOException, GeneralSecurityException {
        for (int turn = 0; turn < 10; turn++) {
            link.ask(ByteBuffer.allocate(9).put(HAVE).putLong(thing.id).array(), 9);
            long until = Sender.now() + 300;
            while (Sender.now() < until) {
                ByteBuffer answer = next(50);
                if (answer != null && answer.get() == HAVE && answer.remaining() >= 8 && answer.getLong() == thing.id) return;
            }
        }
    }

    /** False if the Mac has it no more. */
    private boolean fetch(long id, long size, OutputStream out, boolean isThing) throws IOException, GeneralSecurityException {
        long count = (size + PIECE - 1) / PIECE, first = 0, next = 0, told = 0;
        Part[] open = new Part[WINDOW];
        Pace pace = new Pace();
        ByteBuffer ask = ByteBuffer.allocate(13 + 4 * MOST);
        while (first < count) {
            int waiting = 0;
            for (long n = first; n < next; n++) { Part part = open[(int) (n % WINDOW)]; if (part.bytes == null && !part.isLost) waiting++; }
            ask.clear();
            for (long n = first; n < next && waiting < pace.window; n++) {
                Part part = open[(int) (n % WINDOW)];
                if (part.isLost) { add(part, id, ask); waiting++; }
            }
            while (next < count && next - first < WINDOW && waiting < pace.window) {
                Part part = open[(int) (next % WINDOW)] = new Part();
                part.number = (int) next++;
                add(part, id, ask);
                waiting++;
            }
            send(ask);
            long latest = -1;
            for (ByteBuffer answer = next(20); answer != null; answer = next(0)) {
                byte kind = answer.get();
                if (answer.remaining() < 8 || answer.getLong() != id) continue;
                if (kind == GONE) return false;
                if (kind != PIECES || answer.remaining() < 8) continue;
                pace.took(Sender.now() - start - (answer.getInt() & 0xFFFFFFFFL));
                long number = answer.getInt() & 0xFFFFFFFFL;
                if (number < first || number >= next) continue;
                Part part = open[(int) (number % WINDOW)];
                if (part.bytes != null) continue;
                if (answer.remaining() != Math.min(PIECE, size - number * PIECE)) return false;
                part.bytes = new byte[answer.remaining()];
                answer.get(part.bytes);
                part.isLost = false;
                pace.arrived();
                latest = Math.max(latest, part.askedAt);
            }
            while (first < next && open[(int) (first % WINDOW)].bytes != null) {
                out.write(open[(int) (first % WINDOW)].bytes);
                open[(int) (first++ % WINDOW)] = null;
            }
            long before = Math.max(pace.late(), latest < 0 ? 0 : pace.before(latest));
            for (long n = first; n < next; n++) {
                Part part = open[(int) (n % WINDOW)];
                if (part.bytes == null && !part.isLost && part.askedAt < before) { part.isLost = true; pace.lost(); }
            }
            pace.judge();
            if (isThing && Sender.now() - told > 200) { told = Sender.now(); taker.progress(first * PIECE); }
        }
        return true;
    }

    private void add(Part part, long id, ByteBuffer ask) throws GeneralSecurityException {
        if (ask.position() == 0) ask.put(PIECES).putLong(id).putInt((int) (Sender.now() - start));
        ask.putInt(part.number);
        part.askedAt = Sender.now();
        part.isLost = false;
        if (!ask.hasRemaining()) send(ask);
    }

    private void send(ByteBuffer ask) throws GeneralSecurityException {
        if (ask.position() > 0) link.ask(ask.array(), ask.position());
        ask.clear();
    }

    /** What the Mac answered, or null after `wait` ms. */
    private ByteBuffer next(long wait) throws IOException {
        link.check();
        if (Sender.now() - heard > 15_000) throw new IOException("The Mac stopped answering");
        byte[] body = link.answer(wait);
        if (body == null || body.length == 0) return null;
        heard = Sender.now();
        return ByteBuffer.wrap(body);
    }
}
