"""A stand-in for kscreenlocker's `authenticator` (PamAuthenticators).

Semantics mirrored from kscreenlocker master
(greeter/pamauthenticators.cpp, greeter/pamauthenticator.cpp, greeter/worker/main.cpp):

* `startAuthenticating()` always calls `tryUnlock()`; since the 6.7 PAM rework it has
  no "already authenticating" guard.
* `tryUnlock()` bails when `busy`, otherwise sets busy and runs `Authenticate()`.
* The PAM worker answers a second `Authenticate()` with an immediate `Failure` while it
  is already inside `pam_authenticate` (`Worker::authenticate()`).
* When a prompt arrives, `PamAuthenticator::promptInternal()` sets busy back to false,
  emits `promptForSecret`/`prompt` synchronously, and only then records `m_pendingPrompt`,
  so a synchronous `respond()` inside the signal handler sees no pending prompt and drops
  the password.
* `promptForSecret` is sticky: `respond()` clears only the pending reply, never the
  string, so `Boolean(promptForSecret || prompt)` stays true for the rest of the session.
* `respond()` without a pending prompt drops the password (qCWarning only).
* Failures arriving within 2 s of each other mark the authenticator unavailable.
"""

from PySide6.QtCore import Property, QDateTime, QObject, QTimer, Signal, Slot


class MockAuthenticator(QObject):
    promptChanged = Signal()
    promptForSecretChanged = Signal()
    infoMessageChanged = Signal()
    errorMessageChanged = Signal()
    busyChanged = Signal()
    stateChanged = Signal()
    inPasswordDelayChanged = Signal()
    authenticatorChanged = Signal()
    authenticatorTypesChanged = Signal()
    succeeded = Signal()
    failed = Signal(int, object)
    noninteractiveError = Signal(int, object)
    loginFailedDelayStarted = Signal(int, object, int)

    Idle = 0
    Authenticating = 1
    Regular = 0
    Face = 3

    def __init__(
        self,
        password="correct",
        prompt_delay_ms=10,
        verify_delay_ms=10,
        prompt_kind="secret",
        prompt_text="Password: ",
        face_outcomes=None,
        face_delay_ms=20,
        parent=None,
    ):
        super().__init__(parent)
        self.password = password
        self.fail_when_stopped = False
        self.prompt_delay_ms = prompt_delay_ms
        self.verify_delay_ms = verify_delay_ms
        self.prompt_kind = prompt_kind
        self.prompt_text = prompt_text
        self.face_outcomes = list(face_outcomes) if face_outcomes is not None else ["fail"]
        self.face_delay_ms = face_delay_ms

        self._busy = False
        self._prompt = ""
        self._prompt_for_secret = ""
        self._info_message = ""
        self._error_message = ""
        self._unlocked = False
        self._state = self.Idle
        self._had_prompt = False
        self._authenticator = self.Regular

        self._pending = False
        self._in_authenticate = False
        self._unavailable = False
        self._failed_count = 0
        self._last_failed_ms = None
        self._face_in_authenticate = False
        self._face_generation = 0
        self._emitting_face_failure = False
        self.authenticator_changed_during_face_failure = False

        self.events = []
        self._t0 = QDateTime.currentMSecsSinceEpoch()
        self.start_calls = 0
        self.real_conversations = 0
        self.face_conversations = 0
        self.bogus_failures = 0
        self.dropped_passwords = []
        self.delivered_passwords = []
        self.prompt_count = 0


    def _set_busy(self, value):
        if self._busy != value:
            self._busy = value
            self.busyChanged.emit()

    def _set_state(self, value):
        if self._state != value:
            self._state = value
            self.stateChanged.emit()

    busy = Property(bool, lambda self: self._busy, notify=busyChanged)
    prompt = Property(str, lambda self: self._prompt, notify=promptChanged)
    promptForSecret = Property(
        str, lambda self: self._prompt_for_secret, notify=promptForSecretChanged
    )
    infoMessage = Property(str, lambda self: self._info_message, notify=infoMessageChanged)
    errorMessage = Property(str, lambda self: self._error_message, notify=errorMessageChanged)
    unlocked = Property(bool, lambda self: self._unlocked, notify=succeeded)
    state = Property(int, lambda self: self._state, notify=stateChanged)
    hadPrompt = Property(bool, lambda self: self._had_prompt)
    inPasswordDelay = Property(bool, lambda self: False, notify=inPasswordDelayChanged)
    authenticatorTypes = Property(int, lambda self: 0, notify=authenticatorTypesChanged)

    def _get_authenticator(self):
        return self._authenticator

    def _set_authenticator(self, value):
        if self._authenticator == value:
            return
        if self._emitting_face_failure:
            self.authenticator_changed_during_face_failure = True
        self._authenticator = value
        self._face_generation += 1
        self._face_in_authenticate = False
        self._pending = False
        self._in_authenticate = False
        self._prompt = ""
        self._prompt_for_secret = ""
        self._info_message = ""
        self._error_message = ""
        self._set_busy(False)
        self._set_state(self.Idle)
        self._event(f"authenticator -> {value}")
        self.promptChanged.emit()
        self.promptForSecretChanged.emit()
        self.infoMessageChanged.emit()
        self.errorMessageChanged.emit()
        self.authenticatorChanged.emit()
        self.startAuthenticating()

    authenticator = Property(
        int, _get_authenticator, _set_authenticator, notify=authenticatorChanged
    )

    @property
    def unavailable(self):
        return self._unavailable

    @Slot()
    def startAuthenticating(self):
        self.start_calls += 1
        self._event(
            f"startAuthenticating #{self.start_calls} "
            f"(conversation in flight: {self._in_authenticate}, "
            f"prompt pending: {self._pending})"
        )
        if self._authenticator == self.Face:
            self._try_face_unlock()
        else:
            self._try_unlock()
        self._set_state(self.Authenticating)

    @Slot()
    def stopAuthenticating(self):
        if self.fail_when_stopped:
            self.failed.emit(0, self)
        self._face_generation += 1
        self._face_in_authenticate = False
        self._pending = False
        self._prompt = ""
        self._prompt_for_secret = ""
        self._info_message = ""
        self._error_message = ""
        self._in_authenticate = False
        self._set_busy(False)
        self._set_state(self.Idle)
        self.promptChanged.emit()
        self.promptForSecretChanged.emit()

    @Slot()
    def cancel(self):
        self.stopAuthenticating()

    @Slot(str)
    def respond(self, response):
        if not self._pending:
            self.dropped_passwords.append(response)
            self._event("respond -> DROPPED (no pending prompt)")
            return
        self.delivered_passwords.append(response)
        self._event(f"respond -> delivered ({len(response)} chars)")
        self._pending = False
        QTimer.singleShot(self.verify_delay_ms, lambda: self._verify(response))

    def fingerprint_failure(self):
        """A scan that did not match: failed(Fingerprint, auth), and the interactive
        conversation it runs beside is left alone."""
        self._event("failed(Fingerprint): password prompt stays open")
        self.failed.emit(1, self)

    def set_info_message(self, message):
        self._info_message = message
        self.infoMessageChanged.emit()

    def reset_prompt(self):
        """What PamAuthenticators::onAuthenticatorChanged() does before it starts
        authenticating: the prompt members are empty and the change signals fire with
        no prompt behind them."""
        self._event("promptForSecretChanged('') after an authenticator reset")
        self._prompt = ""
        self._prompt_for_secret = ""
        self.promptChanged.emit()
        self.promptForSecretChanged.emit()

    def drop_prompt_to_idle(self):
        """A conversation ends and returns state to Idle while promptForSecret stays
        sticky, without emitting failed(0) (e.g. backend reset or cancellation)."""
        self._event("state -> Idle with sticky promptForSecret (no pending prompt)")
        self._pending = False
        self._in_authenticate = False
        self._set_busy(False)
        self._set_state(self.Idle)

    def _event(self, what):
        self.events.append(f"{QDateTime.currentMSecsSinceEpoch() - self._t0:6d} ms  {what}")

    def _try_unlock(self):
        if self._busy or self._unavailable:
            return
        self._set_busy(True)
        if self._in_authenticate:
            QTimer.singleShot(0, self._authenticate_failed)
            return
        self._in_authenticate = True
        self.real_conversations += 1
        QTimer.singleShot(self.prompt_delay_ms, self._prompt_for_password)

    def _authenticate_failed(self):
        self._set_busy(False)
        self.bogus_failures += 1
        self._event(f"refused #{self.bogus_failures} (conversation in flight)")
        self._record_failure()
        self._set_state(self.Idle)
        self.failed.emit(0, self)

    def _record_failure(self):
        now_ms = QDateTime.currentMSecsSinceEpoch()
        if self._last_failed_ms is not None and now_ms - self._last_failed_ms < 2000:
            self._failed_count += 1
            if self._failed_count > 3:
                self._unavailable = True
        else:
            self._failed_count = 0
        self._last_failed_ms = now_ms

    def _prompt_for_password(self):
        self._set_busy(False)
        self.prompt_count += 1
        self._had_prompt = True
        if self.prompt_kind == "echo":
            self._prompt = self.prompt_text
            self._event(f"prompt('{self.prompt_text}'): echo-on")
            self.promptChanged.emit()
        else:
            self._prompt_for_secret = self.prompt_text
            self._event(f"promptForSecret('{self.prompt_text}')")
            self.promptForSecretChanged.emit()
        self._pending = True

    def _verify(self, password):
        self._in_authenticate = False
        self._set_state(self.Idle)
        if password == self.password:
            self._unlocked = True
            self._event("verify -> SUCCESS")
            self.succeeded.emit()
            return
        self._event("verify -> failure")
        self._record_failure()
        self.failed.emit(0, self)

    def _try_face_unlock(self):
        if self._busy or self._unavailable or self._face_in_authenticate:
            return
        self._set_busy(True)
        self._face_in_authenticate = True
        self.face_conversations += 1
        outcome = self.face_outcomes.pop(0) if self.face_outcomes else "fail"
        generation = self._face_generation
        self._event(f"face attempt #{self.face_conversations} -> {outcome}")
        QTimer.singleShot(
            self.face_delay_ms, lambda: self._finish_face(generation, outcome)
        )

    def _finish_face(self, generation, outcome):
        if generation != self._face_generation or not self._face_in_authenticate:
            return
        self._face_in_authenticate = False
        self._set_busy(False)
        self._set_state(self.Idle)
        if outcome == "success":
            self._unlocked = True
            self._event("face verify -> SUCCESS")
            self.succeeded.emit()
        elif outcome in ("timeout", "unavailable"):
            self._event("face verify -> no result")
        else:
            self._event("face verify -> failure")
            self._record_failure()
            self._emitting_face_failure = True
            try:
                self.failed.emit(0, self)
            finally:
                self._emitting_face_failure = False
