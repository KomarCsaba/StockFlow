-- 006: visszavonható sessionök
-- A session aláírt cookie-ban él, ezért a szerver nem tudja törölni. Minden
-- session megjegyzi a felhasználó bejelentkezéskori session_version értékét;
-- a verzió növelése (jelszócsere, inaktiválás, szerepkörváltás) a felhasználó
-- összes meglévő sessionjét érvényteleníti a következő kérésnél.
ALTER TABLE users ADD COLUMN session_version INTEGER NOT NULL DEFAULT 1;
