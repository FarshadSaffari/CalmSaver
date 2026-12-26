import signal
import sys

from gi.repository import GLib

from .app import App


def main() -> int:
    if "--self-test" in sys.argv:
        from .selftest import run
        return run(sys.argv[sys.argv.index("--self-test") + 1])
    app = App()
    for code in (signal.SIGINT, signal.SIGTERM):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, code, app.quit)
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
