#include "PadInput.h"
#include <iostream>
#include <stdexcept>

using bg3se::pad::Input;
using Action = Input::Action;
void Check(bool ok, char const* message) { if (!ok) throw std::runtime_error(message); }

// SDL controller button numbers.
constexpr int A = 0, B = 1, X = 2, Y = 3, Back = 4, Start = 6, DpadUp = 11, DpadDown = 12;

int main() {
    try {
        Input input;
        auto time = Input::Time{};
        Input::Bindings chords{};
        chords[Input::Chord(DpadDown, B)] = chords[Input::Chord(Y, B)] = true;
        chords[Input::Chord(B, Back)] = chords[Input::Chord(Back, B)] = chords[Input::Chord(Y, Back)] = true;
        auto press = [&](int button) { return input.Process(button, true, 7, time); };
        auto release = [&](int button) { return input.Process(button, false, 7, time); };
        auto replays = [&]() { int count = 0; while (input.TakeReplay(time)) ++count; return count; };

        Check(press(B) == Action::Pass && release(B) == Action::Pass, "nothing published: the pad is the game's");
        Check(input.Publish("world/1", chords, time) && input.Owned(time), "world chords published");

        Check(press(B) == Action::Consume && !input.Poll(time), "modifier press swallowed without a command");
        Check(press(DpadDown) == Action::Consume, "chord button swallowed");
        auto event = input.Poll(time);
        Check(event && event->Chord == Input::Chord(DpadDown, B) && event->Context == "world/1", "chord queued once");
        Check(!input.Poll(time), "one press, one command");
        Check(release(DpadDown) == Action::Consume, "chord button release consumed");
        Check(release(B) == Action::Consume && replays() == 0, "modifier after a chord is swallowed, not replayed");

        Check(press(B) == Action::Consume, "lone tap held back");
        Check(release(B) == Action::Replay, "lone tap replayed on release");
        auto down = input.TakeReplay(time);
        Check(down && down->Button == B && down->Pressed && down->Which == 7, "replay presses the modifier first");
        Check(!input.TakeReplay(time), "replayed release waits for the hold time");
        time += Input::ReplayHold;
        auto up = input.TakeReplay(time);
        Check(up && up->Button == B && !up->Pressed, "replayed release follows");
        Check(replays() == 0 && !input.Poll(time), "exactly one press and one release, and no command");

        // Y ends the turn: it must never leak, whatever order the buttons come up in.
        press(B);
        Check(press(Y) == Action::Consume && input.Poll(time)->Chord == Input::Chord(Y, B), "B + Y is a command");
        Check(release(B) == Action::Consume, "modifier let go first");
        Check(release(Y) == Action::Consume && replays() == 0, "Y release still swallowed");

        press(B);
        Check(press(A) == Action::Consume && !input.Poll(time), "unbound button under a modifier is swallowed");
        Check(release(A) == Action::Consume, "its release too");
        Check(release(B) == Action::Consume && replays() == 0, "a hold that touched another button is not a tap");

        press(Back);
        Check(press(B) == Action::Consume && input.Poll(time)->Chord == Input::Chord(B, Back), "first modifier down wins; B is the chord key");
        release(B); release(Back);
        Check(replays() == 0, "neither modifier replayed after their chord");
        Check(press(A) == Action::Pass && release(A) == Action::Pass, "unbound bare button is the game's");

        // Context change mid-hold, as a chord's own command causes: a context that still
        // binds the modifier keeps the hold, so the next chord under it still works.
        press(B);
        input.Publish("world/2", chords, time);
        auto kept = (press(Y), input.Poll(time));
        Check(kept && kept->Chord == Input::Chord(Y, B) && kept->Context == "world/2", "a hold kept by the new context makes its chord there");
        release(Y);
        Check(release(B) == Action::Consume && replays() == 0, "the kept hold, used, is neither replayed nor leaked");
        // A context that no longer binds the modifier: the hold is the old context's.
        Input::Bindings bare{};
        bare[Input::Chord(Y)] = true;
        input.Publish("world/2a", chords, time);
        press(B);
        input.Publish("menu/0", bare, time);
        Check(press(Y) == Action::Consume && !input.Poll(time), "a hold the new context does not bind swallows Y without a command");
        release(Y);
        Check(release(B) == Action::Consume && replays() == 0, "old hold neither replayed nor leaked");
        input.Publish("world/2b", chords, time);
        press(B); press(DpadDown);
        input.Publish("world/3", chords, time);
        Check(!input.Poll(time), "context change drops the queued chord");
        Check(release(DpadDown) == Action::Consume && release(B) == Action::Consume && replays() == 0, "both releases consumed once");
        press(B); release(B);
        input.Reset();
        Check(input.TakeReplay(time) && !input.TakeReplay(time), "a replayed press is out before the reset");
        time += Input::ReplayHold;
        Check(input.TakeReplay(time) && replays() == 0, "its release still follows, once");

        // A context that binds the modifier alone (the graph's reader on bare Back) takes its lone
        // tap as a command and gives the game nothing; its chords still work.
        {
            Input::Bindings reader{};
            reader[Input::Chord(Back)] = reader[Input::Chord(X, Back)] = reader[Input::Chord(Y, Back)] = true;
            input.Publish("graph/1", reader, time);
            Check(press(Back) == Action::Consume && !input.Poll(time), "bound bare modifier is still held back");
            Check(release(Back) == Action::Consume && replays() == 0, "its lone tap is not replayed");
            auto tap = input.Poll(time);
            Check(tap && tap->Chord == Input::Chord(Back) && tap->Context == "graph/1", "its lone tap is the layer's command");
            press(Back);
            Check(press(X) == Action::Consume && input.Poll(time)->Chord == Input::Chord(X, Back), "Back + X still a chord");
            release(X);
            Check(release(Back) == Action::Consume && !input.Poll(time) && replays() == 0, "no bare command after a chord");
        }

        // Lease expiry releases everything.
        input.Publish("world/4", chords, time);
        press(B);
        time += Input::Lease;
        Check(!input.Owned(time), "expired lease owns nothing");
        Check(press(Y) == Action::Consume && !input.Poll(time), "Y under a hold that outlived its lease stays swallowed");
        release(Y);
        Check(release(B) == Action::Consume && replays() == 0, "expired hold not replayed");
        Check(press(B) == Action::Pass && release(B) == Action::Pass, "after expiry B is the game's");
        Check(press(Y) == Action::Pass && release(Y) == Action::Pass, "after expiry Y is the game's");

        // A removed controller sends no releases.
        input.Publish("world/5", chords, time);
        press(B);
        input.Disconnect();
        Check(press(Y) == Action::Pass && release(Y) == Action::Pass, "disconnect leaves nothing captured");
        release(B);

        // Bare owned buttons (navigation settings on the pad).
        Input::Bindings menu{};
        menu[Input::Chord(DpadUp)] = menu[Input::Chord(B)] = true;
        input.Publish("menu/1", menu, time);
        Check(press(B) == Action::Consume && input.Poll(time)->Chord == Input::Chord(B), "bare B owned, not a modifier");
        Check(release(B) == Action::Consume && replays() == 0, "bare release consumed, no replay");
        Check(press(X) == Action::Pass && release(X) == Action::Pass, "unowned button passes");

        input.Publish("world/6", chords, time);
        for (size_t i = 0; i <= Input::Capacity; ++i) { press(B); press(Y); release(Y); release(B); }
        Check(!input.Poll(time), "overflow cancels the whole burst");

        input.WindowFocus(false);
        Check(!input.Available() && !input.Publish("world/7", chords, time), "background client owns nothing");
        Check(press(B) == Action::Pass && release(B) == Action::Pass, "background pad passes");
        input.WindowFocus(true);

        // The off switch: everything passes, nothing is replayed.
        input.Publish("world/8", chords, time);
        press(B);
        input.SetEnabled(false);
        Check(!input.Enabled() && !input.Available(), "switched off");
        Check(!input.Publish("world/8", chords, time) && !input.Owned(time), "switched off cannot publish");
        release(B);
        Check(replays() == 0, "a hold cut by the switch is not replayed");
        for (int button : {A, B, X, Y, Back, Start, DpadDown}) {
            Check(press(button) == Action::Pass && release(button) == Action::Pass, "switched off passes every button");
        }
        Check(!input.Poll(time) && replays() == 0, "switched off queues and replays nothing");
        input.SetEnabled(true);
        Check(input.Publish("world/9", chords, time) && press(B) == Action::Consume, "switched on again");
        release(B);

        time += Input::ReplayHold;
        Check(replays() == 2, "the lone tap above was replayed, press and release");
        // The scanner on the bare d-pad: bare d-pad and R3 owned beside B + d-pad chords.
        constexpr int R3 = 8, DpadLeft = 13;
        Input::Bindings scanner = chords;
        scanner[Input::Chord(DpadUp)] = scanner[Input::Chord(DpadDown)] = scanner[Input::Chord(DpadLeft)] = true;
        scanner[Input::Chord(R3)] = scanner[Input::Chord(DpadUp, B)] = true;
        input.Publish("world/10", scanner, time);
        Check(press(DpadUp) == Action::Consume && input.Poll(time)->Chord == Input::Chord(DpadUp), "bare d-pad up owned");
        Check(release(DpadUp) == Action::Consume, "its release consumed");
        Check(press(R3) == Action::Consume && input.Poll(time)->Chord == Input::Chord(R3), "bare R3 owned");
        release(R3);
        press(B);
        Check(press(DpadUp) == Action::Consume && input.Poll(time)->Chord == Input::Chord(DpadUp, B), "B + d-pad up is a chord, not the bare button");
        release(DpadUp);
        Check(release(B) == Action::Consume && replays() == 0, "B after its chord is not replayed");
        // Jump from B + d-pad up: the game gets its own d-pad up, once, press then release.
        Check(input.Tap(DpadUp, time), "tap accepted");
        auto tapDown = input.TakeReplay(time);
        Check(tapDown && tapDown->Button == DpadUp && tapDown->Pressed && tapDown->Which == 7, "tap presses the game's button");
        Check(!input.TakeReplay(time), "tap release waits for the hold time");
        time += Input::ReplayHold;
        auto tapUp = input.TakeReplay(time);
        Check(tapUp && tapUp->Button == DpadUp && !tapUp->Pressed && replays() == 0, "tap releases once");
        Check(!input.Poll(time), "a tap queues no command");
        Check(press(DpadUp) == Action::Consume && input.Poll(time), "a tap leaves the bare ownership as it was");
        release(DpadUp);
        Check(!input.Tap(-1, time) && !input.Tap(Input::Buttons, time), "out-of-range tap refused");
        // Leaving the plain HUD (aiming): the bare buttons are not published and go to the game.
        input.Publish("world/10", chords, time);
        Check(press(DpadUp) == Action::Pass && release(DpadUp) == Action::Pass, "unpublished bare d-pad is the game's");
        Check(press(R3) == Action::Pass && release(R3) == Action::Pass, "unpublished bare R3 is the game's");

        // B + a left stick flick: one cursor step, given when the stick comes back to the middle.
        // Virtual buttons from FlickFirst, eight directions clockwise from up; SDL's y grows down.
        constexpr int FlickUp = Input::FlickFirst, FlickRight = Input::FlickFirst + 2, FlickDownLeft = Input::FlickFirst + 5;
        Input::Bindings flicks = chords;
        flicks[Input::Chord(FlickUp, B)] = flicks[Input::Chord(FlickRight, B)] = flicks[Input::Chord(FlickDownLeft, B)] = true;
        input.Publish("world/flick", flicks, time);
        // Both axes, x then y; true when the game is shown both centred.
        auto stick = [&](int x, int y) { bool centredX = input.Axis(0, x, time); bool centredY = input.Axis(1, y, time); return centredX && centredY; };
        // The layer renews its context every frame, then asks for events.
        auto flicked = [&]() { input.Publish("world/flick", flicks, time); auto event = input.Poll(time); return event ? event->Chord : -1; };
        Check(!input.Axis(1, -30000, time) && !input.Axis(1, 0, time), "no modifier held: the stick is the game's");
        press(B);
        Check(stick(0, -20000) && flicked() == -1, "B held: the game sees the stick centred, and nothing while it is pushed");
        Check(stick(0, -30000) && flicked() == -1, "still pushed, still nothing");
        Check(stick(0, -4000) && flicked() == Input::Chord(FlickUp, B) && flicked() == -1, "one flick up, given as the stick comes back");
        stick(25000, 0); stick(0, 0);
        Check(flicked() == Input::Chord(FlickRight, B), "a flick right");
        stick(-20000, 20000); stick(0, 0);
        Check(flicked() == Input::Chord(FlickDownLeft, B), "a flick down and left, the furthest push deciding");
        stick(20000, 20000); stick(0, 0);
        Check(flicked() == -1, "an unbound direction is swallowed");
        stick(0, -12000); stick(0, 0);
        Check(flicked() == -1, "a nudge short of the flick distance is no flick");
        // Held out, it repeats as Shift with a held movement key does: after 0.35 s, then every 0.1 s.
        stick(0, -30000);
        time += std::chrono::milliseconds(340);
        Check(flicked() == -1, "held out: nothing before the repeat delay");
        time += std::chrono::milliseconds(10);
        Check(flicked() == Input::Chord(FlickUp, B) && flicked() == -1, "the first step comes at 0.35 s");
        time += std::chrono::milliseconds(90);
        Check(flicked() == -1, "the next waits 0.1 s");
        time += std::chrono::milliseconds(10);
        Check(flicked() == Input::Chord(FlickUp, B), "then one every 0.1 s");
        stick(25000, 0);
        time += std::chrono::milliseconds(100);
        Check(flicked() == Input::Chord(FlickRight, B), "turned while held, it repeats the new way");
        stick(0, 0);
        Check(flicked() == -1, "coming back after repeats adds no step");
        time += std::chrono::milliseconds(400);
        Check(flicked() == -1, "and nothing repeats once it is back");
        stick(0, -30000); time += std::chrono::milliseconds(200); stick(0, 0);
        Check(flicked() == Input::Chord(FlickUp, B) && flicked() == -1, "a quick flick is still one step");
        Check(release(B) == Action::Consume && replays() == 0, "B after a flick is not replayed");
        Check(!input.Axis(1, -30000, time) && !input.Axis(1, 0, time), "B up: the stick is the game's again");
        Check(!input.TakeStick(), "a stick taken and given back in the middle needs no correction");
        // A walk the modifier interrupts: the stick must come back to the middle first.
        stick(0, -30000); press(B);
        auto centred = input.TakeStick();
        Check(centred && centred->X == 0 && centred->Y == 0 && centred->Which == 7 && !input.TakeStick(),
            "B down mid-walk: the game is shown the stick centred at once, not at its next movement");
        Check(stick(0, -30000) && flicked() == -1, "pushed before B: the game sees it centred, no flick yet");
        stick(0, 0); Check(flicked() == -1, "coming back from that walk is no flick");
        stick(0, -30000); stick(0, 0); Check(flicked() == Input::Chord(FlickUp, B), "the next push is");
        stick(30000, 0); release(B);
        auto given = input.TakeStick();
        Check(given && given->X == 30000 && given->Y == 0 && !input.TakeStick(),
            "B up with the stick out: the game is shown where it is at once");
        stick(0, 0);
        Check(flicked() == -1 && replays() == 0, "B let go before the stick came back: no flick, and no B for the game");
        // A hold the lease outlives gives the stick back too.
        stick(0, -30000); press(B); input.TakeStick();
        time += Input::Lease; input.Poll(time);
        auto expired = input.TakeStick();
        Check(expired && expired->Y == -30000, "an expired hold gives the walking stick back");
        release(B); stick(0, 0); input.Publish("world/flick", flicks, time);
        // Back has no flick bound: with Back held the stick stays the game's.
        press(Back);
        Check(!input.Axis(1, -30000, time) && !input.Axis(1, 0, time), "a modifier with no flick bound leaves the stick to the game");
        release(Back); time += Input::ReplayHold; replays();

        // The triggers, axes 4 and 5, as chord buttons from TriggerFirst.
        {
            constexpr int LeftTrigger = Input::TriggerFirst;
            Input::Bindings pulls{};
            pulls[Input::Chord(LeftTrigger, B)] = pulls[Input::Chord(DpadDown, B)] = true;
            input.Publish("world/trigger", pulls, time);
            auto trigger = [&](int value) { return input.Trigger(4, value, 7, time); };
            auto chord = [&]() { auto e = input.Poll(time); return e ? e->Chord : -1; };
            Check(!trigger(30000) && chord() == -1 && !trigger(0), "a bare trigger stays the game's");
            press(B);
            Check(trigger(10000) && chord() == -1, "under B, a half pull is hidden from the game but not yet a press");
            Check(trigger(20000) && chord() == Input::Chord(LeftTrigger, B) && chord() == -1, "past the threshold: one chord");
            Check(trigger(32767) && chord() == -1, "pulled further: no second chord, still hidden");
            Check(trigger(5000) && trigger(500) && !trigger(0), "let go: hidden down to rest, then the game's again");
            release(B);
            Check(replays() == 0, "B that made a trigger chord is not given to the game");
            press(B); trigger(30000); release(B);
            Check(trigger(4000) && trigger(900) && !trigger(0), "B let go first: the trigger stays hidden until it rests");
            chord(); time += Input::ReplayHold; replays();
            Input::Bindings alone{};
            alone[Input::Chord(DpadDown, LeftTrigger)] = true;
            input.Publish("world/trigger-alone", alone, time);
            Check(!trigger(30000) && !trigger(0) && replays() == 0, "a trigger is never a modifier, even when a chord names it");

            // Both triggers: the pair, bare and under B, with nothing held back from the game.
            constexpr int Pair = Input::TriggerPair;
            auto right = [&](int value) { return input.Trigger(5, value, 7, time); };
            Input::Bindings both{};
            both[Input::Chord(Pair)] = both[Input::Chord(Pair, B)] = both[Input::Chord(LeftTrigger, B)] = true;
            input.Publish("world/pair", both, time);
            Check(!trigger(30000) && chord() == -1, "the first trigger alone stays the game's at once");
            Check(right(5000) && chord() == -1, "the second moving: both shown at rest from now");
            Check(right(20000) && chord() == Input::Chord(Pair) && chord() == -1, "the second pulled: the pair, once");
            Check(trigger(30000) && right(32767) && chord() == -1, "held: no second pair");
            Check(trigger(0) && right(10000) && right(500) && !right(0), "each hidden until it rests");
            Check(!trigger(30000) && !trigger(0) && chord() == -1, "after the pair, a lone trigger is the game's again");
            press(B);
            Check(trigger(20000) && chord() == -1, "under B with the pair bound, the trigger's chord waits");
            Check(right(20000) && chord() == Input::Chord(Pair, B) && chord() == -1, "B and both triggers: the pair under B, not B + left trigger");
            trigger(0); right(0);
            Check(chord() == -1, "the waiting chord is dropped by the pair");
            trigger(20000);
            Check(chord() == -1 && trigger(0) && chord() == Input::Chord(LeftTrigger, B), "B + left trigger alone is given when it comes back");
            release(B);
            Check(replays() == 0, "B that made the pair is not given to the game");
            input.Publish("world/flick", flicks, time);
        }

        Check(input.Process(-1, true, 0, time) == Action::Pass && input.Process(Input::Buttons, true, 0, time) == Action::Pass,
            "out-of-range button rejected");
        std::cout << "Pad chord ownership, replay, lease and off switch checks passed\n";
        return 0;
    } catch (std::exception const& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
