// SPDX-License-Identifier: GPL-3.0-or-later
package dev.idroid.panel;

/** Shared host-space transform for Duo rendering and touch. The guest resolution is unchanged. */
final class DuoViewport {
    static final int FIT = 0, STRETCH = 1, CROP = 2;
    static final String PREF = "duo_viewport_mode", WIDGET_COMPAT_PREF = "duo_widget_compat";
    static int validMode(int mode) { return mode >= FIT && mode <= CROP ? mode : STRETCH; }
    static float[] size(float width, float height, float aspect, int mode) {
        if (!(width > 0 && height > 0 && aspect > 0)) return new float[] {0, 0};
        mode = validMode(mode);
        if (mode == STRETCH) return new float[] {width, height};
        float w = mode == CROP ? Math.max(width, height * aspect) : Math.min(width, height * aspect);
        return new float[] {w, w / aspect};
    }
    static float normalize(float point, float origin, float span) {
        return span > 0 ? Math.max(0f, Math.min(1f, (point - origin) / span)) : 0.5f;
    }
    static float portraitX(float u, float v, int q) {
        switch (q & 3) { case 1: return 1f-v; case 2: return 1f-u; case 3: return v; default: return u; }
    }
    static float portraitY(float u, float v, int q) {
        switch (q & 3) { case 1: return u; case 2: return 1f-v; case 3: return 1f-u; default: return v; }
    }
    private DuoViewport() {}
}
