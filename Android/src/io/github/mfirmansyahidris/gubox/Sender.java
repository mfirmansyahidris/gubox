package io.github.mfirmansyahidris.gubox;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.net.SocketAddress;
import java.net.StandardSocketOptions;
import java.nio.ByteBuffer;
import java.nio.channels.DatagramChannel;
import java.nio.channels.SelectionKey;
import java.nio.channels.Selector;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import javax.crypto.spec.SecretKeySpec;

/**
 * The link to guBOX on the Mac over UDP: finds it on the same network or through the internet,
 * then sends files or the screen as fast as the way there allows, or lets Receiver take some. Nothing here needs Android.
 */
final class Sender {
    interface Source {
        String name();
        InputStream open() throws IOException;
        /** Goes to the Mac's clipboard instead of a file. */
        default boolean isText() { return false; }
    }

    interface Listener {
        /** Bytes that arrived, and files that are saved. */
        void progress(long bytes, int files);
    }

    /** What there is to send, one part after another. */
    interface Feed {
        byte[] LATER = {};
        /** The Mac was found. `wake` ends the wait after LATER. */
        default void start(Runnable wake) {}
        /** Up to PART bytes, LATER if there are none just now, null at the end. */
        byte[] next() throws IOException;
        /** For how many ms the oldest part hasn't arrived. */
        default void lag(long time) {}
        default void close() {}
    }

    /** What to do once the Mac is found. */
    interface Job {
        void run(Sender link) throws IOException, GeneralSecurityException;
    }

    /** The Mac takes nothing from this phone just now. */
    static final class Off extends IOException {}

    /** The Mac doesn't want the rest: its window was closed. */
    static final class Closed extends IOException {}

    /** The Mac didn't answer: it sleeps, guBOX is closed or there is no way there. */
    static final class NotFound extends IOException {}

    /** The Mac can't take it, which trying again won't change. */
    static final class Refused extends IOException {
        final boolean isFull;
        Refused(boolean isFull) { this.isFull = isFull; }
    }

    static final int PART = 1120, WINDOW = 1024;
    private static final String[] SERVERS = {"stun.cloudflare.com:3478", "stun.l.google.com:19302"};

    private static final class Part {
        byte[] body;
        int number;
        long sentAt;
        final long madeAt = now();
        boolean isHere, isLost;
    }

    private final Pair pair;
    private final String name;
    private final byte[] session = new byte[16];
    private final SecretKeySpec greeting;
    private final SecureRandom random = new SecureRandom();
    private final Set<SocketAddress> places = Collections.synchronizedSet(new LinkedHashSet<>());
    private final List<String> own = Collections.synchronizedList(new ArrayList<>());
    private volatile boolean isStopped;
    private DatagramChannel channel;
    private Selector selector;
    private final ByteBuffer in = ByteBuffer.allocate(2048);
    /** What the Mac calls itself. */
    String macName = "";

    Sender(Pair pair, String name) throws GeneralSecurityException {
        this.pair = pair;
        this.name = name;
        random.nextBytes(session);
        greeting = Packet.key(pair.key, session, "guBOX greeting");
    }

    void stop() { isStopped = true; }

    /** Returns once the Mac has saved every file. Without files it only says hello. */
    void send(List<Source> files, Listener listener) throws IOException, GeneralSecurityException {
        send(new Row(files), files.size(), listener);
    }

    /** `count`: the files in it. */
    void send(Feed feed, int count, Listener listener) throws IOException, GeneralSecurityException {
        run(link -> {
            feed.start(selector::wakeup);
            new Flow().run(feed, count, listener);
        });
    }

    void run(Job job) throws IOException, GeneralSecurityException {
        channel = DatagramChannel.open();
        selector = Selector.open();
        Meeting meeting = pair.meeting.isEmpty() ? null : new Meeting(pair, session);
        try {
            channel.socket().bind(new InetSocketAddress("0.0.0.0", 0));
            channel.setOption(StandardSocketOptions.SO_BROADCAST, true);
            channel.setOption(StandardSocketOptions.SO_SNDBUF, 1 << 20);
            channel.setOption(StandardSocketOptions.SO_RCVBUF, 1 << 20);
            channel.configureBlocking(false);
            channel.register(selector, SelectionKey.OP_READ);
            for (String address : pair.addresses) places.add(new InetSocketAddress(address, pair.port));
            Thread thread = null;
            if (meeting != null) {
                thread = new Thread(() -> meet(meeting));
                thread.start();
            }
            mac = greet();
            key = Packet.key(pair.key, dataKeySalt, "guBOX data");
            job.run(this);
        } finally {
            isStopped = true;
            channel.close();
            selector.close();
        }
    }

    // MARK: Finding the Mac

    private byte[] dataKeySalt;
    private SocketAddress mac;
    private SecretKeySpec key;
    private long asks;

    private SocketAddress greet() throws IOException, GeneralSecurityException {
        byte[] hello = name.getBytes(StandardCharsets.UTF_8);
        long start = now(), last = 0;
        while (now() - start < 12_000) {
            check();
            if (now() - last >= 250) {
                last = now();
                Set<SocketAddress> all = new LinkedHashSet<>();
                synchronized (places) { all.addAll(places); }
                all.addAll(neighbours());
                for (SocketAddress place : all) try_(Packet.make(Packet.HELLO, session, random.nextLong(), hello, hello.length, greeting), place);
            }
            selector.select(50);
            selector.selectedKeys().clear();
            for (SocketAddress from; (from = receive()) != null; ) {
                byte[] body = Packet.open(in.array(), in.limit(), session, greeting);
                if (body == null) {
                    stunAnswer(in.array(), in.limit());
                } else if (in.get(0) == Packet.KNOCK && places.size() < 32) {
                    if (places.add(from)) last = 0;
                } else if (in.get(0) == Packet.WELCOME && body.length >= 16) {
                    dataKeySalt = new byte[32];
                    System.arraycopy(session, 0, dataKeySalt, 0, 16);
                    System.arraycopy(body, 0, dataKeySalt, 16, 16);
                    macName = new String(body, 16, body.length - 16, StandardCharsets.UTF_8);
                    return from;
                }
            }
        }
        throw new NotFound();
    }

    /** Everyone on the networks this phone is on, its own hotspot too. */
    private List<SocketAddress> neighbours() {
        List<SocketAddress> found = new ArrayList<>();
        try {
            for (NetworkInterface network : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!network.isUp() || network.isLoopback() || network.isPointToPoint()) continue;
                for (InterfaceAddress address : network.getInterfaceAddresses()) {
                    if (address.getBroadcast() != null && address.getAddress().isSiteLocalAddress()) found.add(new InetSocketAddress(address.getBroadcast(), pair.port));
                }
            }
        } catch (IOException e) {
            // The other ways are left.
        }
        return found;
    }

    /** On a thread of its own, as each step can take seconds. */
    private void meet(Meeting meeting) {
        try {
            byte[] question = new byte[20];
            random.nextBytes(question);
            ByteBuffer.wrap(question).putShort((short) 1).putShort((short) 0).putInt(0x2112A442);
            for (int turn = 0; turn < 10 && own.isEmpty() && !isStopped; turn++) {
                if (turn % 4 == 0) for (String server : SERVERS) {
                    int at = server.indexOf(':');
                    for (InetAddress address : InetAddress.getAllByName(server.substring(0, at))) {
                        if (address.getAddress().length != 4) continue;
                        try_(question, new InetSocketAddress(address, Integer.parseInt(server.substring(at + 1))));
                        break;
                    }
                }
                Thread.sleep(150);
            }
            meeting.call(new ArrayList<>(own));
            for (int turn = 0; turn < 20 && !isStopped; turn++) {
                for (String address : meeting.answer()) {
                    int at = address.indexOf(':');
                    places.add(new InetSocketAddress(address.substring(0, at), Integer.parseInt(address.substring(at + 1))));
                    turn = 20;
                }
                Thread.sleep(400);
            }
        } catch (IOException | GeneralSecurityException | InterruptedException | IllegalArgumentException e) {
            // The same network is left.
        } finally {
            meeting.clear();
        }
    }

    private void stunAnswer(byte[] bytes, int size) {
        ByteBuffer all = ByteBuffer.wrap(bytes, 0, size);
        if (size < 32 || all.getInt(4) != 0x2112A442) return;
        for (int at = 20; at + 12 <= size; at += 4 + ((all.getShort(at + 2) + 3) & 0xFFFC)) {
            if (all.getShort(at) != 0x20 || all.getShort(at + 2) != 8) continue;
            int port = (all.getShort(at + 6) ^ 0x2112) & 0xFFFF, ip = all.getInt(at + 8) ^ 0x2112A442;
            own.add((ip >>> 24) + "." + (ip >> 16 & 255) + "." + (ip >> 8 & 255) + "." + (ip & 255) + ":" + port);
            return;
        }
    }

    // MARK: The files

    /** The files as one row of bytes, as IncomingFiles.swift reads them. */
    private static final class Row implements Feed {
        private final List<Source> files;
        private int file = -1;
        private InputStream open;
        private final byte[] block = new byte[4 + 64 * 1024];
        private ByteBuffer rest = ByteBuffer.allocate(0);
        private boolean isDone;

        Row(List<Source> files) { this.files = files; }

        @Override public byte[] next() throws IOException {
            ByteArrayOutputStream part = new ByteArrayOutputStream(PART);
            while (part.size() < PART) {
                if (!rest.hasRemaining()) {
                    if (isDone) break;
                    fill();
                }
                int count = Math.min(rest.remaining(), PART - part.size());
                part.write(rest.array(), rest.position(), count);
                rest.position(rest.position() + count);
            }
            return part.size() == 0 ? null : part.toByteArray();
        }

        private void fill() throws IOException {
            if (open == null) {
                file++;
                if (file == files.size()) {
                    isDone = true;
                    rest = ByteBuffer.allocate(4);
                    return;
                }
                byte[] name = ("{\"name\":" + quoted(files.get(file).name()) + (files.get(file).isText() ? ",\"kind\":\"text\"}" : "}")).getBytes(StandardCharsets.UTF_8);
                open = files.get(file).open();
                rest = ByteBuffer.allocate(4 + name.length).putInt(name.length).put(name);
                rest.flip();
                return;
            }
            int size = 0;
            for (int n; size < block.length - 4 && (n = open.read(block, 4 + size, block.length - 4 - size)) >= 0; ) size += n;
            if (size == 0) close();
            ByteBuffer.wrap(block).putInt(size);
            rest = ByteBuffer.wrap(block, 0, 4 + size);
        }

        @Override public void close() {
            try {
                if (open != null) open.close();
            } catch (IOException e) {
                // It has been read.
            }
            open = null;
        }
    }

    static String quoted(String text) {
        StringBuilder out = new StringBuilder("\"");
        for (char c : text.toCharArray()) {
            if (c == '"' || c == '\\' || c < 32) out.append(String.format("\\u%04x", (int) c)); else out.append(c);
        }
        return out.append('"').toString();
    }

    /** Keeps as many parts under way as the network takes, and sends again what got lost. */
    private final class Flow {
        private final ArrayDeque<Part> open = new ArrayDeque<>();
        private final byte[] body = new byte[8 + PART];
        private long number, start = now(), heard = now();
        private final Pace pace = new Pace();
        /** This phone's own queue. */
        private boolean isFull;
        private int next, files;
        private long arrived;

        void run(Feed feed, int count, Listener listener) throws IOException, GeneralSecurityException {
            boolean isRead = false;
            long told = 0, toldBytes = 0;
            try {
                while (!isRead || !open.isEmpty()) {
                    check();
                    isFull = false;
                    boolean isIdle = false;
                    int waiting = 0;
                    for (Part part : open) if (!part.isHere && !part.isLost) waiting++;
                    for (Part part : open) {
                        if (waiting >= pace.window || isFull) break;
                        if (part.isLost && !part.isHere) { transmit(part); waiting++; }
                    }
                    while (!isRead && !isFull && waiting < pace.window && open.size() < WINDOW) {
                        byte[] bytes = feed.next();
                        if (bytes == null) { isRead = true; break; }
                        if (bytes == Feed.LATER) { isIdle = true; break; }
                        Part part = new Part();
                        part.body = bytes;
                        part.number = next++;
                        open.add(part);
                        transmit(part);
                        waiting++;
                    }
                    selector.select(isFull ? 2 : isIdle && open.isEmpty() ? 500 : 20);
                    selector.selectedKeys().clear();
                    while (receive() != null) {
                        byte[] ack = in.get(0) == Packet.ACK ? Packet.open(in.array(), in.limit(), session, key) : null;
                        if (ack != null) take(ByteBuffer.wrap(ack));
                    }
                    lose(pace.late());
                    pace.judge();
                    feed.lag(open.isEmpty() ? 0 : now() - open.peek().madeAt);
                    if (now() - heard > 15_000) throw new IOException("The Mac stopped answering");
                    if (now() - told > 200 && arrived != toldBytes) { told = now(); toldBytes = arrived; listener.progress(arrived, files); }
                }
                if (files < count) throw new IOException("Not every file arrived");
                listener.progress(arrived, files);
            } finally {
                feed.close();
            }
        }

        private void transmit(Part part) throws GeneralSecurityException {
            part.sentAt = now();
            ByteBuffer.wrap(body).putInt(part.number).putInt((int) (part.sentAt - start)).put(part.body);
            isFull = !try_(Packet.make(Packet.DATA, session, number++, body, 8 + part.body.length, key), mac);
            // Next time round.
            part.isLost = isFull;
        }

        private void take(ByteBuffer ack) throws IOException {
            if (ack.remaining() < 11 + WINDOW / 8) return;
            heard = now();
            int first = ack.getInt();
            double time = (now() - start) - (ack.getInt() & 0xFFFFFFFFL);
            files = Math.max(files, ack.getShort() & 0xFFFF);
            byte state = ack.get();
            if (state == 3) throw new Closed();
            if (state == 4) throw new Off();
            if (state != 0) throw new Refused(state == 1);
            pace.took(time);
            long latest = -1;
            for (Part part : open) {
                int bit = part.number - first - 1;
                boolean isHere = part.number < first || bit >= 0 && bit < WINDOW && (ack.get(11 + bit / 8) >> (bit % 8) & 1) != 0;
                if (isHere && !part.isHere) {
                    part.isHere = true;
                    arrived += part.body.length;
                    pace.arrived();
                }
                if (part.isHere) latest = Math.max(latest, part.sentAt);
            }
            while (!open.isEmpty() && open.peek().isHere && open.peek().number < first) open.poll();
            // One sent well after them is there already.
            if (latest >= 0) lose(pace.before(latest));
        }

        private void lose(long before) {
            for (Part part : open) {
                if (part.isHere || part.isLost || part.sentAt >= before) continue;
                part.isLost = true;
                pace.lost();
            }
        }
    }

    // MARK: What waits on the Mac, for Receiver

    void ask(byte[] body, int size) throws GeneralSecurityException { try_(Packet.make(Packet.ASK, session, asks++, body, size, key), mac); }

    /** What the Mac answered, or null after `wait` ms. */
    byte[] answer(long wait) throws IOException {
        for (boolean hasWaited = wait == 0; ; hasWaited = true) {
            while (receive() != null) {
                byte[] body = in.get(0) == Packet.PIECE ? Packet.open(in.array(), in.limit(), session, key) : null;
                if (body != null) return body;
            }
            if (hasWaited) return null;
            selector.select(wait);
            selector.selectedKeys().clear();
        }
    }

    // MARK: The socket

    private SocketAddress receive() throws IOException {
        in.clear();
        SocketAddress from;
        try {
            from = channel.receive(in);
        } catch (java.net.PortUnreachableException e) {
            return null;
        }
        in.flip();
        return from;
    }

    /** False when the network is gone or this phone's queue is full just now. */
    private boolean try_(byte[] packet, SocketAddress to) {
        try {
            return channel.send(ByteBuffer.wrap(packet), to) > 0;
        } catch (IOException e) {
            return false;
        }
    }

    void check() throws IOException {
        if (isStopped) throw new java.io.InterruptedIOException();
    }

    static long now() { return System.nanoTime() / 1_000_000; }
}
