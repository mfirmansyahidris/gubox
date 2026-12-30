package io.github.mfirmansyahidris.gubox;

/** How many parts may be under way at once: as many as the network takes. */
final class Pace {
    double window = 32;
    /** A trip there and back, in ms. */
    double trip = 200;
    private double limit = Sender.WINDOW;
    private int lost;
    private long countedAt = Sender.now();

    void took(double time) { if (time >= 0) trip = trip * 0.875 + time * 0.125; }

    void arrived() { window = Math.min(Sender.WINDOW, window + (window < limit ? 1 : 8 / window)); }

    void lost() { lost++; }

    /** Those sent before this are lost once one that was sent at `latest` is there. */
    long before(long latest) { return latest - (long) Math.max(15, trip / 4); }

    /** Those sent before this are lost in any case. */
    long late() { return Sender.now() - (long) Math.max(300, trip * 3); }

    /** Once for each trip there and back. A few lost parts are normal on a wireless network; many mean it is too fast. */
    void judge() {
        if (Sender.now() - countedAt < trip) return;
        if (lost > 4 + window / 12) window = limit = Math.max(16, window * (lost > window / 2 ? 0.5 : 0.75));
        lost = 0;
        countedAt = Sender.now();
    }
}
