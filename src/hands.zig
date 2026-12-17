// Blender poses use the handle axis as the origin. The wrist, elbow and
// contact point stay in the same frame as the moving door, mug or crest.
const art = @import("art.zig");
const rig = @import("rig.zig");
const d = @import("draw.zig");

pub const Pose = struct {
    curl: f32 = 0,
    point: f32 = 0,
    flat: bool = false,

    fn local(self: Pose, bone: art.Id) d.T {
        if (self.flat) return rig.pose(bone, .flat);
        const rest = rig.pose(bone, .rest);
        if (self.point > 0) return rig.blend(rest, rig.pose(bone, .point), self.point);
        if (self.curl > 0) return rig.blend(rest, rig.pose(bone, .grip), self.curl);
        return rest;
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
    art.draw(.{ .p = root, .x = x * size, .y = d.cross(z, x) * size, .z = reach }, .hand_sleeve);
}

const digits = [_][3]art.Id{
    .{ .hand_thumb_base, .hand_thumb_mid, .hand_thumb_tip },
    .{ .hand_index_base, .hand_index_mid, .hand_index_tip },
    .{ .hand_middle_base, .hand_middle_mid, .hand_middle_tip },
    .{ .hand_ring_base, .hand_ring_mid, .hand_ring_tip },
    .{ .hand_pinky_base, .hand_pinky_mid, .hand_pinky_tip },
};

pub fn hand(wrist: d.T, forearm: d.V, side: f32, pose: Pose) void {
    var palm = rig.compose(wrist, pose.local(.hand_palm));
    sleeve(forearm, palm, pose.flat);
    // Mirror the complete finger chain in palm space for the left glove.
    palm.x *= d.s(side);
    art.draw(palm, .hand_palm);
    for (digits) |digit| {
        var parent = palm;
        for (digit) |bone| {
            parent = rig.compose(parent, pose.local(bone));
            art.draw(parent, bone);
        }
    }
}

test "scene keeps the fingertip at the crest and the fingers wrapped around the handle" {
    const expect = @import("std").testing.expect;
    const shapes = @import("shapes.zig");
    for ([_]Pose{ .{ .point = 1 }, .{ .curl = 1 } }) |pose| {
        const palm = pose.local(.hand_palm);
        var index = palm;
        for (digits[1]) |bone| index = rig.compose(index, pose.local(bone));
        const tip = index.move(0, 0, 0.116).p;
        if (pose.point > 0) {
            // Wrist offset from player.takeAim. The centre of the finger pad
            // sits just above the contact, with the tip touching the rim.
            const delta = tip + d.v(0.127, 0.093, -0.508);
            try expect(@abs(delta[0]) < 0.01 and @abs(delta[2]) < 0.01);
            try expect(delta[1] > 0 and delta[1] < 0.03);
        } else {
            try expect(palm.p[1] > 0 and tip[1] < 0 and tip[2] < 0);
            try expect(tip[1] > shapes.cupRadius - shapes.grip);
        }
    }
}
