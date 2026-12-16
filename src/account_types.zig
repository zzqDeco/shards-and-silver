// Shared with the native account editors through game_constants.h.
pub const Page = enum(c_int) { login, register, recover };
pub const Status = enum(c_int) { ready, sending, name, password, code, denied, busy, offline, receipt, logout_failed, restoring, retry_restore, session_only, clear_failed, save_failed };
