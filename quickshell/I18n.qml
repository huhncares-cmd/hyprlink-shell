pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "settings.js" as Parts

// Texts in the language of the shell: the one of the system, or the one chosen in the settings. The
// English text is the key, locale/<language>.json holds the others; qs_common.py reads the same files
// and HyprLink follows the same setting. Every binding with tr() follows `language` by itself.
Singleton {
    id: root

    readonly property string system: Parts.systemLanguage(name => Quickshell.env(name) ?? "")
    readonly property string language: Settings.values.language === "auto" ? system : Settings.values.language
    readonly property var locale: Qt.locale(language === "de" ? "de_DE" : "en_US")
    readonly property var texts: language === "en" ? ({}) : read(file.text())

    function read(text: string): var {
        try {
            return JSON.parse(text);
        } catch (e) {
            console.warn("I18n: no texts for " + root.language);
            return {};
        }
    }

    // {name} in the text is replaced from `values`.
    function tr(text: string, values: var): string {
        const out = root.texts[text] || text;
        return values ? out.replace(/\{(\w+)\}/g, (all, name) => values[name] === undefined ? all : String(values[name])) : out;
    }

    // "1 window" or "3 windows"; both texts contain {n} or the number itself
    function count(n: int, one: string, many: string): string {
        return tr(n === 1 ? one : many, { n: n });
    }

    function percent(value: int): string {
        return value + (root.language === "de" ? "\u00a0%" : "%");
    }

    // Names of days and months. The format is a text as well: every language has its own order.
    function date(day: var, format: string): string {
        return root.locale.toString(day, tr(format));
    }

    FileView {
        id: file
        path: Quickshell.shellPath("locale/" + (root.language === "en" ? "de" : root.language) + ".json")
        blockLoading: true
    }
}
