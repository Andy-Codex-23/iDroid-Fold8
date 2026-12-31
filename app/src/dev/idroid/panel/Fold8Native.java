// SPDX-License-Identifier: GPL-3.0-or-later
package dev.idroid.panel;

import java.util.Collections;
import java.util.List;

/** Fold8 guest framebuffer experiment. Inner is portrait in the panel protocol; the Duo rotates it. */
final class Fold8Native {
    static final int[] OUTER = {1248, 1972}, INNER = {1848, 2448};
    static void addArgs(List<String> cmd) {
        Collections.addAll(cmd, "--panel", spec(OUTER), "--panel2", spec(INNER));
    }
    static String spec(int[] p) { return p[0] + "x" + p[1]; }
    private Fold8Native() {}
}
