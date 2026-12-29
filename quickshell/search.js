.pragma library
// What the launcher and the emoji picker know: how well something fits what was typed, what is used
// often, sums and websites.

// "Größe" and "grosse" are the same word.
function fold(text) {
    return text.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/ß/g, "ss");
}

// 0 = does not fit, 100 = the same. Both are folded. `loose` also takes letters in their order: "frfx".
function score(query, text, loose) {
    if (query === "" || text === "") return 0;
    if (text === query) return 100;
    if (!loose && !text.includes(query)) return 0; // most of them, and quickly: the emoji have 40000 words
    const words = text.split(/[\s\-_.:,()]+/);
    if (text.startsWith(query)) return words[0] === query ? 96 : 90;
    if (words.includes(query)) return 85;
    if (words.some(w => w.startsWith(query))) return 80;
    if (loose && query.length > 1 && words.map(w => w.charAt(0)).join("").startsWith(query)) return 70;
    if (query.length > 1 && text.includes(query)) return 60;
    if (!loose || query.length < 3) return 0;
    let at = text.indexOf(query[0]);
    const first = at;
    for (let i = 1; i < query.length && at >= 0; i++) at = text.indexOf(query[i], at + 1);
    const close = at < 0 ? 0 : query.length / (at - first + 1);
    return close > 0.5 ? 45 * close : 0;
}

// Every word that was typed has to fit one of the `fields`, a list of [folded text, weight].
function best(query, fields, loose) {
    const fits = part => Math.max(0, ...fields.map(f => score(part, f[0], loose) * f[1]));
    const parts = query.split(/\s+/).filter(p => p !== "").map(fits);
    return parts.length === 0 || parts.includes(0) ? 0 : Math.max(fits(query), parts.reduce((a, b) => a + b) / parts.length);
}

// ---- habits ---------------------------------------------------------------------------------------
// { name: [weight, day] }: every use counts 1 and is worth half after 30 days.
function weight(entry, today) {
    return Array.isArray(entry) ? (Number(entry[0]) || 0) * Math.pow(0.5, Math.max(0, today - (Number(entry[1]) || 0)) / 30) : 0;
}

function used(habits, name, today) {
    const out = Object.assign({}, habits, { [name]: [Math.round((weight(habits[name], today) + 1) * 1000) / 1000, today] });
    const kept = {};
    for (const key of mostUsed(out, today).slice(0, 100)) kept[key] = out[key];
    return kept;
}

function mostUsed(habits, today) {
    return Object.keys(habits).sort((a, b) => weight(habits[b], today) - weight(habits[a], today));
}

// ---- sums -----------------------------------------------------------------------------------------
const functions = {
    sqrt: Math.sqrt, wurzel: Math.sqrt, sin: Math.sin, cos: Math.cos, tan: Math.tan, ln: Math.log, log: Math.log10, abs: Math.abs, round: Math.round
};
const constants = { pi: Math.PI, "π": Math.PI, e: Math.E };

// "3,5 * (2 + 1)", "2^10", "100 + 19%", "sqrt 2" as a number, null if it is no sum. No eval().
function calculate(text) {
    const tokens = text.toLowerCase().match(/\d+(?:[.,]\d+)?|[.,]\d+|[a-zπ]+|\S/g) ?? [];
    let at = 0;
    const next = (...wanted) => wanted.includes(tokens[at]) ? tokens[at++] : "";

    function sum() {
        let value = product().value;
        for (let sign = next("+", "-", "−"); sign !== ""; sign = next("+", "-", "−")) {
            const right = product();
            const part = right.percent ? value * right.value : right.value; // 100 + 19% = 119
            value = sign === "+" ? value + part : value - part;
        }
        return value;
    }
    function product() {
        let left = power();
        for (let sign = next("*", "×", "x", "·", "/", "÷", ":"); sign !== ""; sign = next("*", "×", "x", "·", "/", "÷", ":")) {
            const right = power().value;
            left = { value: "/÷:".includes(sign) ? left.value / right : left.value * right, percent: false };
        }
        return left;
    }
    function power() {
        if (next("-", "−")) return { value: -power().value, percent: false };
        let value = atom();
        if (next("^")) value = Math.pow(value, power().value);
        return next("%") ? { value: value / 100, percent: true } : { value: value, percent: false };
    }
    function atom() {
        const token = tokens[at++] ?? "";
        if (/^[\d.,]/.test(token)) return Number(token.replace(",", "."));
        if (Object.prototype.hasOwnProperty.call(functions, token)) return functions[token](atom());
        if (Object.prototype.hasOwnProperty.call(constants, token)) return constants[token];
        if (token === "(") {
            const value = sum();
            if (next(")") || at >= tokens.length) return value; // the last bracket may still be missing
        }
        return NaN;
    }

    if (tokens.length < 2 || !/[\d)πie%]\s*$/.test(text.toLowerCase())) return null;
    const value = sum();
    return at === tokens.length && Number.isFinite(value) ? value : null;
}

// Without the noise of binary fractions: 0.1 + 0.2 is 0.3.
function rounded(value) {
    return String(Number(value.toPrecision(12)));
}

// ---- the web --------------------------------------------------------------------------------------
const sites = [
    { key: "g", name: "Google", url: "https://www.google.com/search?q=" },
    { key: "wiki", name: "Wikipedia", url: "https://{language}.wikipedia.org/w/index.php?search=" },
    { key: "yt", name: "YouTube", url: "https://www.youtube.com/results?search_query=" },
    { key: "gh", name: "GitHub", url: "https://github.com/search?q=" },
    { key: "so", name: "Stack Overflow", url: "https://stackoverflow.com/search?q=" },
];

function siteUrl(site, text, language) {
    return site.url.replace("{language}", language) + encodeURIComponent(text);
}

// "archlinux.org/packages" as an address, "" if it is none.
function address(text) {
    if (/^https?:\/\/\S+$/i.test(text)) return text;
    return /^([a-z0-9-]+\.)+[a-z]{2,}(:\d+)?(\/\S*)?$/i.test(text) && !/\.(txt|pdf|png|jpe?g|md|zip|py|js)$/i.test(text) ? "https://" + text : "";
}
