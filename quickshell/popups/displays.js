.pragma library
// Geometry of the desk in DisplaysPopup. A screen is { name, x, y, w, h } in Hyprland's coordinates.

function bounds(screens) {
    if (!screens.length) return { x: 0, y: 0, w: 1, h: 1 };
    const x = Math.min(...screens.map(s => s.x)), y = Math.min(...screens.map(s => s.y));
    return {
        x: x, y: y,
        w: Math.max(...screens.map(s => s.x + s.w)) - x,
        h: Math.max(...screens.map(s => s.y + s.h)) - y
    };
}

function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

// They share a piece of an edge, so the pointer can cross from one to the other.
function touches(a, b) {
    const acrossX = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
    const acrossY = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
    return (acrossX === 0 && acrossY > 0) || (acrossY === 0 && acrossX > 0);
}

// Place along a shared edge: flush at one end or centred when close to it, otherwise where it was
// dropped, but with at least a quarter of the smaller screen in common.
function along(at, size, start, length) {
    const nearest = [start, start + length - size, start + Math.round((length - size) / 2)]
        .sort((a, b) => Math.abs(a - at) - Math.abs(b - at))[0];
    if (Math.abs(nearest - at) < length * 0.2) return nearest;
    const common = Math.round(Math.min(size, length) / 4);
    return Math.max(start - size + common, Math.min(start + length - common, Math.round(at)));
}

// The free place next to one of `anchors` that fits best to where `screen` is now. What counts is on
// which side of the other screen its middle is: 0 is the middle of both, 1 is edge to edge.
function snap(screen, anchors, obstacles) {
    const places = [];
    for (const a of anchors) {
        const x = along(screen.x, screen.w, a.x, a.w), y = along(screen.y, screen.h, a.y, a.h);
        const sideways = (2 * (screen.x - a.x) + screen.w - a.w) / (screen.w + a.w);
        const upright = (2 * (screen.y - a.y) + screen.h - a.h) / (screen.h + a.h);
        const pastX = Math.max(0, Math.abs(sideways) - 1), pastY = Math.max(0, Math.abs(upright) - 1);
        places.push({ x: a.x + a.w, y: y, off: Math.abs(1 - sideways) + pastY },
                    { x: a.x - screen.w, y: y, off: Math.abs(1 + sideways) + pastY },
                    { x: x, y: a.y + a.h, off: Math.abs(1 - upright) + pastX },
                    { x: x, y: a.y - screen.h, off: Math.abs(1 + upright) + pastX });
    }
    const all = bounds(obstacles);
    const best = places.sort((a, b) => a.off - b.off)
        .find(p => !obstacles.some(o => overlaps({ x: p.x, y: p.y, w: screen.w, h: screen.h }, o)));
    return Object.assign({}, screen, best ? { x: best.x, y: best.y } : { x: all.x + all.w, y: all.y });
}

// All screens after `name` was dropped at x, y: it moves next to the others, and those that lost
// their neighbour close the gap.
function settle(screens, name, x, y) {
    let rest = screens.filter(s => s.name !== name);
    const dropped = Object.assign({}, screens.find(s => s.name === name), { x: x, y: y });
    if (!rest.length) return [dropped];
    const done = [snap(dropped, rest, rest)];
    while (rest.length) {
        const next = rest.find(s => done.some(d => touches(s, d)));
        if (next) {
            done.push(next);
            rest = rest.filter(s => s !== next);
            continue;
        }
        const moves = rest.map(s => ({ from: s, to: snap(s, done, done.concat(rest.filter(r => r !== s))) }));
        const way = m => Math.hypot(m.to.x - m.from.x, m.to.y - m.from.y);
        const move = moves.sort((a, b) => way(a) - way(b))[0];
        done.push(move.to);
        rest = rest.filter(s => s !== move.from);
    }
    return screens.map(s => done.find(d => d.name === s.name));
}

// The same arrangement with its upper left corner at 0, 0.
function normalised(screens) {
    const box = bounds(screens);
    return screens.map(s => Object.assign({}, s, { x: Math.round(s.x - box.x), y: Math.round(s.y - box.y) }));
}

// "Laptop" for the built-in panel, otherwise brand and model without repeating the brand.
function label(monitor) {
    if (/^(eDP|LVDS)/i.test(monitor.name)) return "Laptop";
    const brand = (monitor.make || "").split(/[\s,]/)[0], model = monitor.model || "";
    if (!brand) return model || monitor.name;
    if (!model || /^0x/i.test(model) || model.toLowerCase() === brand.toLowerCase()) return brand;
    return model.toLowerCase().startsWith(brand.toLowerCase()) ? model : brand + " " + model;
}
