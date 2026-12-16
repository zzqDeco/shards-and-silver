// Logical UI and camera coordinates sit at the center of the larger render
// target. The final blit crops the excess to match the drawable aspect ratio.
pub const width = 1280;
pub const height = 720;
pub const fullWidth = 1600;
pub const fullHeight = 864;
pub const cx = width / 2;
pub const cy = height / 2;
pub const left = cx - fullWidth / 2;
pub const top = cy - fullHeight / 2;
