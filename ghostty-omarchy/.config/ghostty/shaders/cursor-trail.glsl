// A short, tapered comet trail, colored by the active Ghostty theme.
// Increase DURATION for a longer-lived trail; lower OPACITY for subtlety.
const float DURATION = 0.18;
const float OPACITY = 0.48;

float roundedBox(vec2 point, vec2 halfSize) {
    vec2 q = abs(point) - halfSize;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    float age = max(iTime - iTimeCursorChange, 0.0);
    if (iFocus == 0 || age >= DURATION) return;

    // Cursor coordinates identify the top-left corner in shader space.
    vec2 current = iCurrentCursor.xy + iCurrentCursor.zw * vec2(0.5, -0.5);
    vec2 previous = iPreviousCursor.xy + iPreviousCursor.zw * vec2(0.5, -0.5);
    float distanceMoved = length(current - previous);
    if (distanceMoved < 1.0) return;

    // Avoid drawing across the whole terminal on large jumps/scrolls.
    previous = current + (previous - current) * min(1.0, 220.0 / distanceMoved);
    float progress = age / DURATION;
    float fade = (1.0 - progress) * (1.0 - progress);
    float trail = 0.0;
    for (int n = 0; n < 24; n++) {
        float t = float(n) / 23.0;
        vec2 center = mix(previous, current, mix(progress, 1.0, t));
        vec2 size = max(iCurrentCursor.zw * 0.5, vec2(1.0));
        size *= mix(0.18, 0.95, t);
        float d = roundedBox(fragCoord - center, size);
        float core = 1.0 - smoothstep(-0.5, 1.0, d);
        float glow = exp(-max(d, 0.0) / 3.0) * 0.22;
        trail = max(trail, (core + glow) * mix(0.12, 1.0, t));
    }

    // Preserve the real cursor and its text rather than painting over it.
    float cursorDistance = roundedBox(fragCoord - current, iCurrentCursor.zw * 0.5);
    float mask = smoothstep(-0.5, 1.0, cursorDistance);
    float alpha = clamp(trail * fade * OPACITY * mask, 0.0, 1.0);
    fragColor.rgb = mix(fragColor.rgb, iCurrentCursorColor.rgb, alpha);
}
