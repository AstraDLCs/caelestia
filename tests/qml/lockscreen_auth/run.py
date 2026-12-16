"""Behavioural harness for the lock screen authenticator.

Runs the real AuthHandler.qml against mock_auth.MockAuthenticator, which mirrors
kscreenlocker's PAM semantics. The only edits to the component under test are
mechanical: i18ndc() calls are resolved to their source string (KLocalizedContext
only exists inside kscreenlocker_greet) and ScreenLocker.Authenticator.Fingerprint
is inlined as its numeric value.

Every scenario asserts on the user-visible symptom: "I typed the correct password
and the session did not unlock".

Usage: python3 run.py [A B C F D]
"""

import re
import shutil
import sys
import tempfile
from pathlib import Path

from PySide6.QtCore import QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine
from PySide6.QtTest import QTest

from mock_auth import MockAuthenticator

REPO_ROOT = Path(__file__).resolve().parents[3]
AUTH_HANDLER = (
    REPO_ROOT
    / "src/kde/shells/caelestia.desktop/contents/lockscreen/components/AuthHandler.qml"
)

HARNESS_QML = """import QtQuick

Item {
    id: harness

    property string password: ""
    property int attempt: 0
    property int keypress: 0
    property bool authing: h.isAuthenticating
    property bool blocked: h.graceLocked
    property string message: h.authMessage
    property bool faceAuthEnabled: true
    property bool facePamReady: false
    property int maxFaceAuthTries: 3
    property bool triggerFaceAuthOnWake: true
    property int faceAttemptTimeout: 15000
    property int faceStart: 0
    property int faceWake: 0
    property int passwordTyped: 0
    property int faceAbort: 0
    property int sessionStart: 0
    property int faceTries: h.faceTries
    property bool faceActive: h.faceActive
    property bool faceAvailable: h.faceAvailable
    property bool faceDisabled: h.faceDisabledDueToTries
    property bool supportsFace: h.supportsFaceAuthenticator

    onAttemptChanged: if (harness.password.length > 0) h.startLogin(harness.password)
    onKeypressChanged: h.ensureAuthenticating()
    onFaceStartChanged: h.startFaceAuth()
    onFaceWakeChanged: h.triggerFaceOnWake()
    onPasswordTypedChanged: h.passwordEdited()
    onFaceAbortChanged: h.abortFaceAuth()
    onSessionStartChanged: h.prepareFaceSession()

    AuthHandler {
        id: h

        authenticatorTarget: authenticator
        faceAuthEnabled: harness.faceAuthEnabled
        facePamReady: harness.facePamReady
        maxFaceAuthTries: harness.maxFaceAuthTries
        triggerFaceAuthOnWake: harness.triggerFaceAuthOnWake
        faceAttemptTimeout: harness.faceAttemptTimeout
    }
}
"""

I18N_CALL = re.compile(r"i18ndc\((?:[^()]*)\)", re.DOTALL)
KSCREENLOCKER_IMPORT = re.compile(r"^import org\.kde\.kscreenlocker.*\n", re.MULTILINE)

KEEP_ALIVE = []


class Driver:
    def __init__(self, root):
        self.root = root

    def attempt(self, password):
        self.root.setProperty("password", password)
        self.root.setProperty("attempt", self.root.property("attempt") + 1)

    def keypress(self):
        self.root.setProperty("keypress", self.root.property("keypress") + 1)

    def _bump(self, name):
        self.root.setProperty(name, self.root.property(name) + 1)

    def set_face_pam_ready(self, ready=True):
        self.root.setProperty("facePamReady", ready)

    def set_face_timeout(self, ms):
        self.root.setProperty("faceAttemptTimeout", ms)

    def start_face(self):
        self._bump("faceStart")

    def wake_face(self):
        self._bump("faceWake")

    def type_password(self):
        self._bump("passwordTyped")

    def abort_face(self):
        self._bump("faceAbort")

    def prepare_session(self):
        self._bump("sessionStart")

    @property
    def face_tries(self):
        return self.root.property("faceTries")

    @property
    def face_active(self):
        return self.root.property("faceActive")

    @property
    def face_available(self):
        return self.root.property("faceAvailable")

    @property
    def face_disabled(self):
        return self.root.property("faceDisabled")

    def destroy(self):
        if self.root is None:
            return
        root = self.root
        self.root = None
        if root in KEEP_ALIVE:
            KEEP_ALIVE.remove(root)
        root.deleteLater()
        QTest.qWait(50)

    @property
    def blocked(self):
        return self.root.property("blocked")

    @property
    def message(self):
        return self.root.property("message")


def build_harness(directory: Path) -> Path:
    source = AUTH_HANDLER.read_text(encoding="utf-8")
    resolved = I18N_CALL.sub(
        lambda match: '"%s"' % re.findall(r'"([^"]*)"', match.group(0))[-1], source
    )
    resolved = resolved.replace("ScreenLocker.Authenticator.Fingerprint", "1")
    resolved = KSCREENLOCKER_IMPORT.sub("", resolved)
    (directory / "AuthHandler.qml").write_text(resolved, encoding="utf-8")
    (directory / "Harness.qml").write_text(HARNESS_QML, encoding="utf-8")
    return directory / "Harness.qml"


def load(build_qml: Path, mock):
    engine = QQmlEngine()
    engine.rootContext().setContextProperty("authenticator", mock)
    KEEP_ALIVE.append(engine)
    component = QQmlComponent(engine, QUrl.fromLocalFile(str(build_qml)))
    KEEP_ALIVE.append(component)
    if component.isError():
        raise RuntimeError("; ".join(error.toString() for error in component.errors()))
    root = component.create()
    if root is None:
        raise RuntimeError("; ".join(error.toString() for error in component.errors()))
    KEEP_ALIVE.append(root)
    return Driver(root)


def report(title, mock, driver):
    print(f"  {title}")
    print(f"    startAuthenticating calls : {mock.start_calls}")
    print(f"    real PAM conversations    : {mock.real_conversations}")
    print(f"    refused attempts          : {mock.bogus_failures}")
    print(f"    authenticator unavailable : {mock.unavailable}")
    print(f"    passwords delivered       : {len(mock.delivered_passwords)}")
    print(f"    passwords dropped         : {len(mock.dropped_passwords)}")
    print(f"    greeter blocked           : {driver.blocked}")
    print(f"    unlocked                  : {mock.unlocked}")
    for event in mock.events:
        print(f"      {event}")


def idle(build_qml):
    """An idle lock screen must not restart a prompt that is already waiting."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(4500)
    report("idle lock screen, no typing", mock, driver)
    return mock.bogus_failures == 0 and not driver.blocked


def verdict(mock, driver):
    """One verdict per scenario: unlocked, and nothing was restarted behind its back."""
    return mock.unlocked and mock.bogus_failures == 0 and not mock.dropped_passwords


def first_attempt(build_qml):
    """The first attempt with the correct password unlocks."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(300)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("first attempt, correct password", mock, driver)
    return verdict(mock, driver)


def failure_after_success(build_qml):
    """Cancellation and late PAM signals must not show failure after success."""
    mock = MockAuthenticator()
    mock.fail_when_stopped = True
    driver = load(build_qml, mock)
    QTest.qWait(300)
    driver.attempt("correct")
    QTest.qWait(200)
    mock.failed.emit(0, mock)
    mock.noninteractiveError.emit(1, mock)
    QTest.qWait(100)
    report("failure emitted during and after successful unlock", mock, driver)
    return verdict(mock, driver) and driver.message == ""


def retry_after_typo(build_qml):
    """A correct password after one typo unlocks."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(300)
    driver.attempt("wrong")
    QTest.qWait(3500)
    driver.attempt("correct")
    QTest.qWait(2000)
    report("correct password after one typo", mock, driver)
    return verdict(mock, driver)


def typing(build_qml):
    """LockScreenUi calls ensureAuthenticating() on every key press, so typing must
    not disturb the prompt that is waiting."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(300)
    for _ in range(8):
        driver.keypress()
        QTest.qWait(60)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("typing the correct password", mock, driver)
    return verdict(mock, driver)


def fingerprint_failure(build_qml):
    """A failed scan runs beside the password prompt, so it must not discard it."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(1500)
    mock.fingerprint_failure()
    for _ in range(4):
        driver.keypress()
        QTest.qWait(60)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("failed fingerprint scan, then the correct password", mock, driver)
    return verdict(mock, driver) and mock.prompt_count == 1


def authenticator_reset(build_qml):
    """The greeter starts with a prompt-less promptForSecretChanged; that must not
    stop the first conversation from being started."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    mock.reset_prompt()
    QTest.qWait(1500)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("prompt-less prompt change, then the correct password", mock, driver)
    return verdict(mock, driver) and mock.prompt_count == 1


def echo_prompt(build_qml):
    """An echo-on prompt is answered with the same field, so it has to hold the guard
    too -- otherwise the heartbeat restarts the conversation it is waiting on."""
    mock = MockAuthenticator(prompt_kind="echo")
    driver = load(build_qml, mock)
    QTest.qWait(1500)
    for _ in range(4):
        driver.keypress()
        QTest.qWait(60)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("echo-on prompt, then the correct password", mock, driver)
    return verdict(mock, driver) and mock.prompt_count == 1


def view_recreated_with_open_prompt(build_qml):
    """Power-cycling the monitor destroys the old QQuickView and creates a new one on
    the same shared PamAuthenticators while a password prompt is still open. The new
    handler must adopt that prompt instead of starting a second conversation."""
    mock = MockAuthenticator()
    driver1 = load(build_qml, mock)
    driver1.keypress()
    QTest.qWait(300)
    driver1.destroy()

    driver2 = load(build_qml, mock)
    QTest.qWait(1200)
    for _ in range(4):
        driver2.keypress()
        QTest.qWait(60)
    driver2.attempt("correct")
    QTest.qWait(1000)
    report("recreated view with an already-open prompt", mock, driver2)
    return verdict(mock, driver2) and mock.prompt_count == 1


def view_recreated_after_failure(build_qml):
    """After a failed login, promptForSecret stays non-empty while state returns to Idle.
    A recreated view must not mistake that sticky string for a live prompt."""
    mock = MockAuthenticator()
    mock._prompt_for_secret = "Password: "
    mock._state = mock.Idle
    driver = load(build_qml, mock)
    QTest.qWait(1500)
    driver.attempt("correct")
    QTest.qWait(1000)
    report("recreated view with sticky prompt after failure (state Idle)", mock, driver)
    return verdict(mock, driver) and mock.prompt_count == 1


def state_idle_clears_prompt(build_qml):
    """If the authenticator returns to Idle while promptForSecret remains sticky,
    AuthHandler must drop promptPending so the next submit starts a fresh prompt
    instead of calling respond() with no pending prompt."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    driver.keypress()
    QTest.qWait(300)
    mock.drop_prompt_to_idle()
    driver.attempt("correct")
    QTest.qWait(1000)
    report("state returns to Idle with sticky prompt, then correct password", mock, driver)
    return verdict(mock, driver) and mock.prompt_count == 2


def localized_pam_message(build_qml):
    """Localized PAM messages are shown verbatim, while localized prompt text is not
    turned into a message."""
    mock = MockAuthenticator(prompt_kind="echo", prompt_text="Passwort: ")
    driver = load(build_qml, mock)
    QTest.qWait(300)
    message = "Das Konto ist gesperrt. Bitte warten."
    mock.set_info_message(message)
    QTest.qWait(100)
    shown = driver.message
    driver.attempt("correct")
    QTest.qWait(1000)
    report("localized PAM message and prompt", mock, driver)
    return verdict(mock, driver) and message in shown and "Passwort:" not in shown


def after_idle(build_qml):
    """Sitting on the lock screen must not stop the next attempt from unlocking."""
    mock = MockAuthenticator()
    driver = load(build_qml, mock)
    QTest.qWait(15000)
    blocked_after_idle = driver.blocked
    driver.attempt("correct")
    QTest.qWait(2000)
    report(
        f"correct password after 15 s idle (blocked before: {blocked_after_idle})",
        mock,
        driver,
    )
    return verdict(mock, driver)


def face_success(build_qml):
    """A successful face authentication unlocks without touching the password."""
    mock = MockAuthenticator(face_outcomes=["success"], face_delay_ms=10)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.start_face()
    QTest.qWait(300)
    report("face authentication succeeds", mock, driver)
    return verdict(mock, driver) and mock.face_conversations == 1 and driver.message == ""


def face_failure_then_password(build_qml):
    """A failed face scan reports the attempt and falls back to the password."""
    mock = MockAuthenticator(face_outcomes=["fail"], face_delay_ms=10)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.start_face()
    QTest.qWait(300)
    message = driver.message
    tries = driver.face_tries
    active = driver.face_active
    driver.attempt("correct")
    QTest.qWait(600)
    report("failed face scan, then the correct password", mock, driver)
    return (
        verdict(mock, driver)
        and tries == 1
        and not active
        and not mock.authenticator_changed_during_face_failure
        and "Face not recognized (1/3)" in message
        and driver.message == ""
    )


def face_max_tries(build_qml):
    """After the configured face attempts, face auth is disabled and password works."""
    mock = MockAuthenticator(face_outcomes=["fail", "fail", "fail"], face_delay_ms=10)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    for _ in range(3):
        driver.start_face()
        QTest.qWait(200)
    tries = driver.face_tries
    disabled = driver.face_disabled
    available = driver.face_available
    message = driver.message
    driver.attempt("correct")
    QTest.qWait(600)
    report("maximum face attempts, then the correct password", mock, driver)
    return (
        verdict(mock, driver)
        and tries == 3
        and disabled
        and not available
        and not mock.authenticator_changed_during_face_failure
        and "Maximum face attempts reached" in message
    )


def face_abort_on_typing(build_qml):
    """Typing a password cancels an active face scan and submits normally."""
    mock = MockAuthenticator(face_outcomes=["timeout"], face_delay_ms=300)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.set_face_timeout(5000)
    driver.start_face()
    QTest.qWait(50)
    was_active = driver.face_active
    driver.type_password()
    QTest.qWait(150)
    aborted = not driver.face_active and mock.authenticator == 0
    driver.attempt("correct")
    QTest.qWait(600)
    report("password typing aborts a face scan", mock, driver)
    return (
        verdict(mock, driver)
        and was_active
        and aborted
        and driver.face_tries == 0
    )


def face_unavailable_watchdog(build_qml):
    """A face provider that stops answering falls back to password via the watchdog."""
    mock = MockAuthenticator(face_outcomes=["unavailable"], face_delay_ms=10)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.set_face_timeout(150)
    driver.start_face()
    QTest.qWait(450)
    message = driver.message
    unavailable = not driver.face_available and not driver.face_active
    driver.attempt("correct")
    QTest.qWait(600)
    report("unavailable face provider falls back to password", mock, driver)
    return (
        verdict(mock, driver)
        and unavailable
        and "Face authentication is unavailable" in message
    )


def face_wake_trigger(build_qml):
    """Resuming from suspend starts face authentication when configured."""
    mock = MockAuthenticator(face_outcomes=["success"], face_delay_ms=10)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.wake_face()
    QTest.qWait(300)
    report("face authentication starts on wake", mock, driver)
    return verdict(mock, driver) and mock.face_conversations == 1


def remembered_face_normalized(build_qml):
    """A remembered Face authenticator is reset when face auth is not usable."""
    mock = MockAuthenticator()
    mock._authenticator = mock.Face
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.prepare_session()
    QTest.qWait(200)
    normalized = mock.authenticator == mock.Regular and not driver.face_active
    driver.attempt("correct")
    QTest.qWait(600)
    report("remembered Face authenticator normalized to Regular", mock, driver)
    return verdict(mock, driver) and normalized


def face_failure_keeps_submitted_password(build_qml):
    """A password submitted during a face scan is delivered when the scan fails."""
    mock = MockAuthenticator(face_outcomes=["fail"], face_delay_ms=200)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.start_face()
    QTest.qWait(50)
    was_active = driver.face_active
    driver.attempt("correct")
    QTest.qWait(1200)
    report("password submitted during a failing face scan", mock, driver)
    return (
        verdict(mock, driver)
        and was_active
        and not mock.authenticator_changed_during_face_failure
        and driver.message == ""
    )


def face_timeout_keeps_submitted_password(build_qml):
    """A queued password is delivered when a silent face scan hits the watchdog."""
    mock = MockAuthenticator(face_outcomes=["timeout"], face_delay_ms=100)
    driver = load(build_qml, mock)
    QTest.qWait(100)
    driver.set_face_pam_ready()
    driver.set_face_timeout(300)
    driver.start_face()
    QTest.qWait(40)
    driver.attempt("correct")
    QTest.qWait(800)
    report("password submitted during a silent face scan", mock, driver)
    return (
        verdict(mock, driver)
        and mock.face_conversations == 1
        and mock.real_conversations == 1
        and driver.message == ""
    )


def recreated_face_scan_arms_watchdog(build_qml):
    """A recreated view adopts an in-flight face scan and arms its watchdog."""
    mock = MockAuthenticator(face_outcomes=["timeout"] * 5, face_delay_ms=100)
    driver1 = load(build_qml, mock)
    QTest.qWait(100)
    driver1.set_face_pam_ready()
    driver1.start_face()
    QTest.qWait(50)
    started = mock.face_conversations == 1
    driver1.destroy()

    driver2 = load(build_qml, mock)
    driver2.set_face_pam_ready()
    driver2.set_face_timeout(150)
    driver2.prepare_session()
    driver2.start_face()
    QTest.qWait(600)
    message = driver2.message
    unavailable = not driver2.face_available and not driver2.face_active
    attempts = mock.face_conversations
    driver2.attempt("correct")
    QTest.qWait(600)
    report("recreated view while a face scan is in flight", mock, driver2)
    return (
        verdict(mock, driver2)
        and started
        and unavailable
        and attempts == 1
        and "Face authentication is unavailable" in message
    )


SCENARIOS = {
    "A": idle,
    "B": first_attempt,
    "C": retry_after_typo,
    "F": typing,
    "G": fingerprint_failure,
    "H": authenticator_reset,
    "I": echo_prompt,
    "J": view_recreated_with_open_prompt,
    "K": view_recreated_after_failure,
    "L": state_idle_clears_prompt,
    "M": failure_after_success,
    "D": after_idle,
    "N": localized_pam_message,
    "O": face_success,
    "P": face_failure_then_password,
    "Q": face_max_tries,
    "R": face_abort_on_typing,
    "S": face_unavailable_watchdog,
    "T": face_wake_trigger,
    "U": remembered_face_normalized,
    "V": face_failure_keeps_submitted_password,
    "W": recreated_face_scan_arms_watchdog,
    "X": face_timeout_keeps_submitted_password,
}


def main(argv):
    selected = [arg.upper() for arg in argv[1:]] or [
        "A",
        "B",
        "C",
        "F",
        "G",
        "H",
        "I",
        "J",
        "K",
        "L",
        "M",
        "N",
    ]
    unknown = [name for name in selected if name not in SCENARIOS]
    if unknown:
        print(f"unknown scenario(s): {', '.join(unknown)}", file=sys.stderr)
        return 2

    build_dir = Path(tempfile.mkdtemp(prefix="caelestia-lock-auth-"))
    try:
        build_qml = build_harness(build_dir)
        app = QGuiApplication([argv[0]])
        results = {}
        for name in selected:
            results[name] = SCENARIOS[name](build_qml)
            print(f"    -> {'ok' if results[name] else 'FAILED'}")
        del app
    finally:
        shutil.rmtree(build_dir, ignore_errors=True)

    failed = [name for name, ok in results.items() if not ok]
    if failed:
        print(
            "lock screen authenticator: "
            f"{len(failed)} scenario(s) failed: {', '.join(failed)}"
        )
        return 1
    print("lock screen authenticator: all scenarios passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
