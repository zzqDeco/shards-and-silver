// Protocol changes must be deliberate. online.zig checks these sizes against
// the Zig structs. generate.zig exports the same contract to C++ and Go.
pub const version = 11;
pub const moveBytes = 44;
pub const snapshotBytes = 1684;
pub const accountBytes = 98;
pub const roleOffset = 20; // Snapshot.gesture.role
