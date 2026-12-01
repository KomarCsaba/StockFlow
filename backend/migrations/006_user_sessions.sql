-- 006: revocable sessions
-- Sessions live in a signed cookie, so the server cannot delete them. Each
-- session remembers the user's session_version from login time; bumping the
-- version (password change, deactivation, role change) invalidates every
-- existing session of that user on their next request.
ALTER TABLE users ADD COLUMN session_version INTEGER NOT NULL DEFAULT 1;
