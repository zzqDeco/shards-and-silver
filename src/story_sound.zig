const r = @import("rules.zig");
const d = @import("draw.zig");
const bar = @import("bar.zig");
const room = @import("layout.zig");
const audio = @import("listener.zig");
const lesson = @import("lesson.zig");
const State = lesson.State;

// The choice appears over the closing shot. Let the laugh finish naturally.
fn timeline(state: State) State {
    if (state.step == .choice) return .{ .step = .ending, .time = lesson.endingSeconds + state.time };
    return state;
}

// Trigger once on crossing a beat. While it plays, follow the moving cup
// and the listener without restarting a clip or firing skipped beats.
fn at(now: State, prev: State, id: audio.Cue, start: f32, duration: f32, p: d.V, gain: f32) void {
    if (now.time < start or now.time >= start + duration + 0.12) return;
    if (prev.step != now.step or prev.time < start) {
        if (now.time < start + duration)
            audio.sound_story(id, p[0], p[1], p[2], gain, duration);
    } else audio.track(id, p, gain);
}

pub fn cues(g: *const r.Game, previous: State) void {
    const now = timeline(g.lesson);
    const prev = timeline(previous);
    if (now.step != prev.step and (prev.step == .bar or prev.step == .ending))
        audio.sound_story(.stop, 0, 0, 0, 0, 0);
    switch (now.step) {
        .bar => {
            const cup = bar.drink(now.time).p;
            at(now, prev, .pour, bar.pourStart + 0.06, bar.pourEnd - bar.pourStart, cup, 0.90);
            at(now, prev, .slide, bar.slideStart, bar.slideEnd - bar.slideStart, cup, 0.85);
        },
        .ending => {
            const guest = room.supperSeat(room.suppers[0], -1).move(0, 3.74, 0);
            at(now, prev, .laugh, 4.70, 1.66, guest.p, 1.0);
            at(now, prev, .reply, 4.96, 0.83, room.highStool(3).move(0, 3.74, 0).p, 0.52);
        },
        else => {},
    }
}
