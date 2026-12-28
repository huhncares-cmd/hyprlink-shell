pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs

// Native Freedesktop notification daemon & history store with inline reply support.
Singleton {
    id: root

    property var toasts: []
    property var history: []
    property bool dnd: false
    property int unreadCount: 0
    property int _nextSeq: 1

    property var _recentSigs: ({})

    // Off in the settings: another notification service can take over.
    LazyLoader {
        active: Settings.on("notifications")
        NotificationServer {
            id: server
            keepOnReload: true
            actionsSupported: true
            bodySupported: true
            bodyMarkupSupported: false
            imageSupported: true
            persistenceSupported: true
            inlineReplySupported: true
            extraHints: ["x-hyprlink-key", "x-hyprlink-reply-key", "x-hyprlink-reply-app"]

            onNotification: (notif) => {
                notif.tracked = true;
                root.handleIncoming(notif);
            }
        }
    }

    function _formatTime(): string {
        return Qt.formatDateTime(new Date(), "HH:mm");
    }

    function _cleanText(raw: string): string {
        if (!raw) return "";
        let s = String(raw);
        // Normalize Freedesktop notification markup tags into clean plain text
        s = s.replace(/<br\s*\/?>/gi, "\n");
        s = s.replace(/<\/?(b|i|u|a|span|font)(\s[^>]*)?>/gi, "");
        // Decode numeric and named HTML entities (&amp;, &#39;, &#x27;, &quot;, &lt;, &gt;, &nbsp;)
        s = s.replace(/&#x([0-9a-fA-F]{1,8});/g, (_, hex) => {
            const cp = parseInt(hex, 16);
            return (isFinite(cp) && cp >= 0 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF)) ? String.fromCodePoint(cp) : "";
        });
        s = s.replace(/&#(\d{1,8});/g, (_, dec) => {
            const cp = parseInt(dec, 10);
            return (isFinite(cp) && cp >= 0 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF)) ? String.fromCodePoint(cp) : "";
        });
        s = s
            .replace(/&nbsp;/gi, " ")
            .replace(/&quot;/gi, "\"")
            .replace(/&apos;/gi, "'")
            .replace(/&lt;/gi, "<")
            .replace(/&gt;/gi, ">")
            .replace(/&amp;/gi, "&");
        // Strip variation selectors / broken control chars except newlines and tabs
        s = s.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "");
        return s.trim();
    }

    function _buildActions(notif: var): var {
        const out = [];
        const raw = notif.actions;
        if (!raw) return out;
        for (let i = 0; i < raw.length; i++) {
            const act = raw[i];
            if (!act) continue;
            const id = (act.identifier || "").trim();
            const label = (act.text || "").trim();
            // Skip redundant generic desktop "Activate" / empty default action pills
            // (clicking the notification body itself still triggers defaultAction).
            if (id === "default" && (label === "" || label.toLowerCase() === "activate" || label.toLowerCase() === "default")) {
                continue;
            }
            out.push({
                index: i,
                identifier: id,
                text: _cleanText(label || id),
                actionObj: act,
            });
        }
        return out;
    }

    function _findDefaultAction(notif: var): var {
        const raw = notif.actions;
        if (!raw) return null;
        for (let i = 0; i < raw.length; i++) {
            if (raw[i] && raw[i].identifier === "default") return raw[i];
        }
        return null;
    }

    function handleIncoming(notif: var) {
        const seq = root._nextSeq++;
        const actions = _buildActions(notif);
        const defaultAction = _findDefaultAction(notif);
        const appName = _cleanText(notif.appName || "System") || "System";
        const summary = _cleanText(notif.summary || "");
        const body = _cleanText(notif.body || "");
        const urgency = notif.urgency;
        const time = _formatTime();
        const isCritical = urgency === NotificationUrgency.Critical;
        const hints = notif.hints || ({});
        const hyprKey = String(hints["x-hyprlink-key"] || hints["x-hyprlink-reply-key"] || "").trim();
        const replyKey = String(hints["x-hyprlink-reply-key"] || "").trim();
        const hasNativeInline = !!notif.hasInlineReply;

        // Deduplicate rapid identical notifications (e.g. app re-posting same toast within 3s)
        const sig = appName + "|" + summary + "|" + body;
        const nowMs = Date.now();
        const prevMs = root._recentSigs[sig] || 0;
        if (prevMs > 0 && (nowMs - prevMs) < 3000) {
            try { notif.expire(); } catch (e) {}
            return;
        }
        const nextSigs = Object.assign({}, root._recentSigs);
        nextSigs[sig] = nowMs;
        for (const k in nextSigs) {
            if ((nowMs - nextSigs[k]) > 15000) delete nextSigs[k];
        }
        root._recentSigs = nextSigs;

        let timeoutMs = 5000;
        if (isCritical) {
            timeoutMs = 0;
        } else if (notif.expireTimeout > 0) {
            timeoutMs = notif.expireTimeout > 100 ? Math.round(notif.expireTimeout) : Math.round(notif.expireTimeout * 1000);
            timeoutMs = Math.max(2500, Math.min(30000, timeoutMs));
        } else if (actions.length > 0 || replyKey !== "" || hasNativeInline) {
            timeoutMs = 10000;
        } else if (urgency === NotificationUrgency.Low) {
            timeoutMs = 3000;
        }

        const histEntry = {
            seq: seq,
            appName: appName,
            summary: summary,
            body: body,
            urgency: urgency,
            time: time,
        };
        root.history = [histEntry].concat(root.history).slice(0, 25);
        if (Theme.activePopup !== "calendar") {
            root.unreadCount = Math.min(99, root.unreadCount + 1);
        }

        if (root.dnd && !isCritical) {
            try { notif.expire(); } catch (e) {}
            return;
        }

        const toastObj = {
            seq: seq,
            notif: notif,
            hyprKey: hyprKey,
            appName: appName,
            summary: summary,
            body: body,
            image: notif.image || "",
            urgency: urgency,
            time: time,
            actions: actions,
            defaultAction: defaultAction,
            replyKey: replyKey,
            hasNativeInline: hasNativeInline,
            inlinePlaceholder: (notif.inlineReplyPlaceholder || "Write a reply…"),
            timeoutMs: timeoutMs,
        };

        try {
            notif.closed.connect(function() {
                root._removeToastOnly(seq);
            });
        } catch (e) {}

        // Replace any existing toast with the same HyprLink phone key instead of stacking duplicates
        let existing = root.toasts;
        if (hyprKey !== "") {
            for (const old of existing) {
                if (old && old.hyprKey === hyprKey && old.notif) {
                    try { old.notif.expire(); } catch (e) {}
                }
            }
            existing = existing.filter(t => !t || t.hyprKey !== hyprKey);
        }
        const nextToasts = [toastObj].concat(existing);
        while (nextToasts.length > 5) {
            const dropped = nextToasts.pop();
            try { if (dropped && dropped.notif) dropped.notif.expire(); } catch (e) {}
        }
        root.toasts = nextToasts;
    }

    function _removeToastOnly(seq: int) {
        const filtered = root.toasts.filter(t => t.seq !== seq);
        if (filtered.length !== root.toasts.length) {
            root.toasts = filtered;
        }
    }

    function dismissToast(seq: int) {
        const item = root.toasts.find(t => t.seq === seq);
        root._removeToastOnly(seq);
        if (item && item.notif) {
            try { item.notif.dismiss(); } catch (e) {}
        }
    }

    function expireToast(seq: int) {
        const item = root.toasts.find(t => t.seq === seq);
        root._removeToastOnly(seq);
        if (item && item.notif) {
            try { item.notif.expire(); } catch (e) {}
        }
    }

    function invokeAction(seq: int, actionIndex: int) {
        const item = root.toasts.find(t => t.seq === seq);
        if (!item) return;
        const act = item.actions.find(a => a.index === actionIndex);
        root._removeToastOnly(seq);
        if (act && act.actionObj) {
            try { act.actionObj.invoke(); } catch (e) {}
        }
        if (item.notif) {
            try { item.notif.dismiss(); } catch (e) {}
        }
    }

    Process { id: replyProc }

    // The text is not passed as an argument: every local user can read those in /proc/<pid>/cmdline.
    function _sendPhoneReply(key: string, text: string) {
        replyProc.command = Theme.bridge(["--phone-reply-stdin"]);
        replyProc.environment = { HYPRLINK_PAYLOAD: JSON.stringify({ key: key, text: text }) };
        replyProc.startDetached();
        replyProc.environment = ({});
    }

    function sendInlineReply(seq: int, text: string) {
        const trimmed = (text || "").trim();
        if (!trimmed) return;
        const item = root.toasts.find(t => t.seq === seq);
        if (!item) return;
        root._removeToastOnly(seq);
        if (item.replyKey && item.replyKey !== "") {
            root._sendPhoneReply(item.replyKey, trimmed);
        } else if (item.hasNativeInline && item.notif) {
            try { item.notif.sendInlineReply(trimmed); } catch (e) {}
        }
        if (item.notif) {
            try { item.notif.dismiss(); } catch (e) {}
        }
    }

    function invokeDefault(seq: int) {
        const item = root.toasts.find(t => t.seq === seq);
        if (!item) return;
        root._removeToastOnly(seq);
        if (item.defaultAction) {
            try { item.defaultAction.invoke(); } catch (e) {}
        }
        if (item.notif) {
            try { item.notif.dismiss(); } catch (e) {}
        }
    }

    function clearAllToasts() {
        const copy = root.toasts.slice();
        root.toasts = [];
        for (const item of copy) {
            try { if (item && item.notif) item.notif.dismiss(); } catch (e) {}
        }
    }

    function removeHistoryItem(seq: int) {
        root.history = root.history.filter(h => h.seq !== seq);
    }

    function clearHistory() {
        root.history = [];
        root.unreadCount = 0;
    }

    function markRead() {
        root.unreadCount = 0;
    }
}
