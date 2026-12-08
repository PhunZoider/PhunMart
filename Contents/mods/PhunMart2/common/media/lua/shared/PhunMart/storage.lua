-- Where PhunMart's files live, on every build. Shared because the server's
-- config files and the client's dump tool both write through it.

local files = {}

-- ---------------------------------------------------------------------------
-- FILE STORAGE
-- 42.23 gives every mod its own folder, Zomboid/mod_storage/<modid>/, reached
-- through getModStorage(). Reads there fall back to the old Zomboid/Lua file
-- when the new one does not exist yet, so a file written by an older build
-- still loads; writes only ever go to the new folder. Older builds have no
-- getModStorage and keep using the Zomboid/Lua globals. Everything that
-- touches a file goes through these helpers so one copy of the mod runs on
-- both.
--
-- getModStorage() picks the mod from the Lua file that calls it, which is
-- this one, so it must be called from here and not passed in from elsewhere.
--
-- Moving files over: that fallback is the only way a mod can read Zomboid/Lua
-- on 42.23, and nothing promises it outlives the move. So on 42.23 a file is
-- copied into mod storage the first time any helper here touches it, and the
-- files a mod names in migrateStorage at startup are copied whether touched
-- or not. The names copied are kept in MIGRATED_LIST so each is copied once.
-- The Zomboid/Lua copy is left where it was, as the way back for anyone
-- returning to an older build.
-- ---------------------------------------------------------------------------
local MOD_ID = "phunmart2"
local MIGRATED_LIST = "storage_migrated.txt"

-- What this session has already checked, and what earlier sessions copied.
local storageSession = {
    seen = {},
    migrated = nil
}

local function modStorage()
    if getModStorage == nil then
        return nil
    end
    return getModStorage()
end

local function storageLines(reader)
    local lines = {}
    local line = reader:readLine()
    while line do
        lines[#lines + 1] = line
        line = reader:readLine()
    end
    reader:close()
    return lines
end

local function migratedNames(storage)
    if storageSession.migrated == nil then
        storageSession.migrated = {}
        local reader = storage:reader(MIGRATED_LIST)
        if reader then
            for _, name in ipairs(storageLines(reader)) do
                if name ~= "" then
                    storageSession.migrated[name] = true
                end
            end
        end
    end
    return storageSession.migrated
end

local function recordMigrated(storage, filename)
    local names = migratedNames(storage)
    names[filename] = true
    local list = {}
    for name in pairs(names) do
        list[#list + 1] = name
    end
    table.sort(list)
    local writer = storage:writer(MIGRATED_LIST)
    if writer then
        writer:write(table.concat(list, "\n") .. "\n")
        writer:close()
    end
end

-- Copy one file into mod storage, once. `keepContents` is false for a file
-- about to be replaced, where copying it first would be wasted work.
local function migrate(storage, filename, keepContents)
    if storageSession.seen[filename] or filename == MIGRATED_LIST then
        return
    end
    storageSession.seen[filename] = true
    if migratedNames(storage)[filename] or not storage:exists(filename) then
        return
    end
    if keepContents then
        -- Read in full before the writer opens: opening it empties the file.
        -- The reader takes the mod storage copy if there is one and the
        -- Zomboid/Lua one if not, so what is written is what the mod would
        -- have read either way.
        local reader = storage:reader(filename)
        if not reader then
            storageSession.seen[filename] = nil
            return
        end
        local text = table.concat(storageLines(reader), "\n")
        local writer = storage:writer(filename)
        if not writer then
            storageSession.seen[filename] = nil
            return
        end
        writer:write(text)
        writer:close()
        print("[" .. MOD_ID .. "] " .. filename .. " is now kept in " .. files.storagePath(filename) ..
                  "; any copy in Zomboid/Lua is no longer read")
    end
    recordMigrated(storage, filename)
end

function files.usesModStorage()
    return getModStorage ~= nil
end

-- Copy the named files into mod storage now, rather than on first use. Call it
-- at startup with every file the mod reads. Does nothing before 42.23.
function files.migrateStorage(filenames)
    local storage = modStorage()
    if not storage then
        return
    end
    for _, filename in ipairs(filenames) do
        migrate(storage, filename, true)
    end
end

-- Forget what this session has checked. Tests use it to stand in for a restart.
function files.resetStorageSession()
    storageSession.seen = {}
    storageSession.migrated = nil
end

-- Where a file is written, for messages people will act on.
function files.storagePath(filename)
    if files.usesModStorage() then
        return "Zomboid/mod_storage/" .. MOD_ID .. "/" .. filename
    end
    return "Zomboid/Lua/" .. filename
end

-- Where a file is looked for, for messages about reading one.
function files.storageReadPaths(filename)
    if files.usesModStorage() then
        return files.storagePath(filename) .. " (or Zomboid/Lua/" .. filename .. ")"
    end
    return files.storagePath(filename)
end

-- A writer, or nil. Replaces the file's contents unless `append` is true.
function files.storageWriter(filename, append)
    local storage = modStorage()
    if storage then
        migrate(storage, filename, append == true)
        if append then
            return storage:appender(filename)
        end
        return storage:writer(filename)
    end
    return getFileWriter(filename, true, append == true)
end

-- A reader with readLine/close, or nil when the file does not exist.
function files.storageReader(filename, createIfNotExists)
    local storage = modStorage()
    if not storage then
        return getFileReader(filename, createIfNotExists == true)
    end
    migrate(storage, filename, true)
    if createIfNotExists and not storage:exists(filename) then
        local w = storage:writer(filename)
        if w then
            w:close()
        end
    end
    return storage:reader(filename)
end

function files.storageExists(filename)
    local storage = modStorage()
    if storage then
        migrate(storage, filename, true)
        return storage:exists(filename)
    end
    local reader = getFileReader(filename, false)
    if reader then
        reader:close()
        return true
    end
    return false
end

return files
