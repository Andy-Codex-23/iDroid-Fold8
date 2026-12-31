// SPDX-License-Identifier: GPL-3.0-or-later
package dev.idroid.panel;

import java.util.ArrayList;
import java.util.Arrays;
public final class Fold8NativeTest {
    public static void main(String[] args) {
        ArrayList<String> cmd = new ArrayList<>();
        Fold8Native.addArgs(cmd);
        if (!cmd.equals(Arrays.asList("--panel", "1248x1972", "--panel2", "1848x2448")))
            throw new AssertionError(cmd);
        for (int[] p : new int[][] {Fold8Native.OUTER, Fold8Native.INNER}) {
            for (int q = 0; q < 4; q++) {
                int w = (q & 1) != 0 ? p[1] : p[0], h = (q & 1) != 0 ? p[0] : p[1];
                float[] fit = DuoViewport.size(w, h, (float) w/h, DuoViewport.FIT);
                if (Math.abs(fit[0] - w) > .001 || Math.abs(fit[1] - h) > .001)
                    throw new AssertionError("not native size");
            }
        }
        System.out.println("Native boot arguments and host geometry verified (not an iOS boot test).");
    }
}
