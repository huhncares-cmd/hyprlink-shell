import QtQuick
import Quickshell.Io

// Runs a command and emits its stdout parsed as JSON.
Process {
    id: proc
    signal result(var data)

    function exec(args: var, extraEnv: var): bool {
        if (proc.running) return false;
        proc.environment = extraEnv || ({});
        proc.command = args;
        proc.running = true;
        return true;
    }

    onExited: proc.environment = ({})

    stdout: StdioCollector {
        onStreamFinished: {
            const raw = text.trim();
            if (!raw) return;
            try {
                proc.result(JSON.parse(raw));
            } catch (e) {
                console.warn("JsonCommand: invalid JSON from", proc.command[1] || proc.command[0]);
            }
        }
    }
}
