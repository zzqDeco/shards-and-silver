// Blender poses use the handle axis as the origin. The wrist, elbow and
// contact point stay in the same frame as the moving door, mug or crest.
const art = @import("art.zig");
const rig = @import("rig.zig");
const d = @import("draw.zig");

// Finger extension leads the wrist. Use time since the actual launch so a
// missed frame never delays the shot or replays it after a network pause.
pub const Flick = struct {
    power: f32,
    snap: f32,
    follow: f32,
    withdraw: f32,

    pub fn sample(power: f32, seconds: f32) Flick {
        const duration = 0.066 - 0.030 * power;
        return .{
            .power = power,
            .snap = d.ease(seconds / duration),
            .follow = d.ease(seconds / (duration + 0.029)),
            .withdraw = d.ease((seconds - 0.052) / (0.068 + 0.036 * power)),
        };
    }

    pub fn pose(self: Flick, reach: f32) Pose {
        return .{
            .point = reach,
            .load = self.power,
            .extension = self.snap * (0.52 + 0.48 * self.power),
        };
    }

    // Lift clear as the index straightens. The follow-through continues along
    // the original impulse even if the crest has already hit an obstacle.
    pub fn stroke(self: Flick, velocity: d.V) d.V {
        const forward = d.norm(velocity);
        const travel = (0.034 + 0.17 * self.power) * self.snap + (0.016 + 0.17 * self.power) * self.follow;
        return forward * d.s(travel) + d.Y * d.s((0.072 + 0.103 * self.power) * self.snap) -
            d.cross(forward, d.Y) * d.s((0.02 + 0.107 * self.power) * self.snap);
    }
};

pub const Pose = struct {
    curl: f32 = 0,
    point: f32 = 0,
    // The guide points throughout. Even at zero pull the striking hand pinches.
    load: ?f32 = null,
    extension: f32 = 0,
    flat: bool = false,

    fn local(self: Pose, bone: art.Id) d.T {
        if (self.flat) return rig.pose(bone, .flat);
        const rest = rig.pose(bone, .rest);
        if (self.point > 0) {
            const power = self.load orelse return rig.blend(rest, rig.pose(bone, .point), self.point);
            const cocked = rig.blend(rig.pose(bone, .ready), rig.pose(bone, .cocked), power);
            const strike = rig.blend(cocked, rig.pose(bone, .extended), self.extension);
            return rig.blend(rest, strike, self.point);
        }
        if (self.curl > 0) return rig.blend(rest, rig.pose(bone, .grip), self.curl);
        return rest;
    }

    fn tip(self: Pose, finger: usize, distance: f32) d.V {
        var joint = self.local(.hand_palm);
        for (digits[finger]) |bone| joint = rig.compose(joint, self.local(bone));
        return joint.move(0, 0, distance).p;
    }

    pub fn fingertip(self: Pose) d.V {
        return self.tip(1, 0.116);
    }
};

fn sleeve(root: d.V, palm: d.T, flat: bool) void {
    const joint = palm.move(0, if (flat) 0.056 else -0.005, -0.148).p;
    const reach = joint - root;
    const size = d.s(@sqrt(d.dot(palm.x, palm.x)));
    const z = d.norm(reach);
    // The forearm can align with the palm normal while pushing the door.
    // In that pose the thumb gives us a stable roll axis instead.
    const x = d.norm(if (flat) d.cross(d.cross(palm.x, z), z) else d.cross(palm.y, z));
    const arm = d.T{ .p = root, .x = x * size, .y = d.cross(z, x) * size, .z = reach };
    // Bring the cuff toward the resting angle of the glove. Anchor the
    // centre of the wrist and let the upper forearm keep its full length.
    var cuff = arm;
    cuff.z = d.mix(reach, d.norm(palm.z) * d.s(@sqrt(d.dot(reach, reach))), 0.21);
    cuff.p = joint - cuff.z;
    art.flex(arm, .hand_sleeve, cuff, d.Z * d.s(3.2), -2.2);
}

const digits = [_][3]art.Id{
    .{ .hand_thumb_base, .hand_thumb_mid, .hand_thumb_tip },
    .{ .hand_index_base, .hand_index_mid, .hand_index_tip },
    .{ .hand_middle_base, .hand_middle_mid, .hand_middle_tip },
    .{ .hand_ring_base, .hand_ring_mid, .hand_ring_tip },
    .{ .hand_pinky_base, .hand_pinky_mid, .hand_pinky_tip },
};

pub fn hand(wrist: d.T, forearm: d.V, side: f32, pose: Pose) void {
    grasp(wrist, forearm, side, pose, pose);
}

// Let the three free fingers curl independently of a thumb and index pinch.
pub fn grasp(wrist: d.T, forearm: d.V, side: f32, pose: Pose, free: Pose) void {
    var palm = rig.compose(wrist, pose.local(.hand_palm));
    sleeve(forearm, palm, pose.flat);
    // Mirror the complete finger chain in palm space for the left glove.
    palm.x *= d.s(side);
    art.draw(palm, .hand_palm);
    for (digits, 0..) |digit, i| {
        const shape = if (i < 2) pose else free;
        var parent = palm;
        for (digit) |bone| {
            const joint = rig.compose(parent, shape.local(bone));
            // Soften only the proximal seam. The fingertip pad and metal
            // segments follow the authored joint exactly, even at full load.
            const socket = rig.compose(parent, rig.pose(bone, .rest));
            art.flex(joint, bone, socket, -d.Z * d.s(6), 0.31);
            parent = joint;
        }
    }
}

test "scene pinches at every pull, keeps three fingers spread and releases the index" {
    const expect = @import("std").testing.expect;
    for (0..11) |step| {
        const power = d.fl(step) / 10;
        const held = Flick.sample(power, 0).pose(1);
        const open = Flick.sample(power, 0.066).pose(1);
        // The two rounded pads touch when their centres are 0.056 apart.
        const gap = held.tip(0, 0.086) - held.tip(1, 0.085);
        try expect(@abs(@sqrt(d.dot(gap, gap)) - 0.056) < 0.003);
        const free = open.tip(0, 0.086) - open.tip(1, 0.085);
        try expect(d.dot(free, free) > 0.12 * 0.12);
        for ([_]Pose{ held, open }) |pose| {
            const middle = pose.tip(2, 0.11);
            const ring = pose.tip(3, 0.10);
            const pinky = pose.tip(4, 0.09);
            try expect(middle[0] < ring[0] and ring[0] < pinky[0]);
            try expect(d.dot(middle - ring, middle - ring) > 0.1 * 0.1);
            try expect(d.dot(pinky - ring, pinky - ring) > 0.1 * 0.1);
        }
    }
}

test "scene points the guide index and wraps fingers around the handle" {
    const expect = @import("std").testing.expect;
    const shapes = @import("shapes.zig");
    for ([_]Pose{ .{ .point = 1 }, .{ .curl = 1 } }) |pose| {
        const palm = pose.local(.hand_palm);
        const tip = pose.fingertip();
        if (pose.point > 0) {
            // Reference the authored point pose independently of wrist placement.
            const delta = tip + d.v(0.127, 0.093, -0.508);
            try expect(@abs(delta[0]) < 0.01 and @abs(delta[2]) < 0.01);
            try expect(delta[1] > 0 and delta[1] < 0.03);
        } else {
            try expect(palm.p[1] > 0 and tip[1] < 0 and tip[2] < 0);
            try expect(tip[1] > shapes.cupRadius - shapes.grip);
        }
    }
}
