-- Shared test helpers loaded by busted before running specs
local helper = {}

local COGINE_LIB_FILES = {
    "lib/error.lua",
    "lib/config.lua",
    "lib/event.lua",
    "lib/logging.lua",
    "lib/expression.lua",
    "lib/command.lua",
    "etc/events.lua"
}

local function joinPath(base, relative)
    if base == "" or base == "." then
        return relative
    end

    return (base:gsub("/+$", "")) .. "/" .. relative
end

local function fileExists(path)
    local file = io.open(path, "r")
    if file then
        file:close()
        return true
    end
    return false
end

local function trim(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Locate a Cogine checkout via COGINE_ROOT, ../Cogine, or Cogine/
helper.cogineRoot = function()
    local candidates = {}
    local envRoot = os.getenv("COGINE_ROOT")

    if type(envRoot) == "string" and envRoot ~= "" then
        candidates[#candidates + 1] = envRoot
    end
    candidates[#candidates + 1] = "../Cogine"
    candidates[#candidates + 1] = "Cogine"

    for _, root in ipairs(candidates) do
        if type(root) == "string" and root ~= "" and fileExists(joinPath(root, "lib/event.lua")) then
            return (root:gsub("/+$", ""))
        end
    end

    error("Unable to locate Cogine checkout; set COGINE_ROOT or place Cogine in ../Cogine or Cogine/.", 2)
end

-- Load Cogine core libraries and event wiring into the current Lua state
helper.loadCogineLibs = function(opts)
    local root = helper.cogineRoot()
    local files = {}

    for _, path in ipairs(COGINE_LIB_FILES) do
        files[#files + 1] = path
    end
    if type(opts) == "table" and opts.commands then
        files[#files + 1] = "etc/commands.lua"
    end

    for _, relative in ipairs(files) do
        local fullPath = joinPath(root, relative)
        local chunk, err = loadfile(fullPath)
        if not chunk then
            error("Failed to load Cogine file '" .. fullPath .. "': " .. tostring(err), 2)
        end
        chunk()
    end
end

-- Load every .lua file listed in a .toc manifest, resolving paths relative to the .toc directory
helper.loadAddonFromToc = function(tocPath)
    local file = assert(io.open(tocPath, "r"), "Unable to open TOC file: " .. tostring(tocPath))
    local contents = file:read("*a")
    file:close()

    local baseDir = tocPath:match("^(.*)/[^/]+$") or ""
    local loaded = {}

    for line in contents:gmatch("[^\r\n]+") do
        local trimmed = trim(line)
        if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:match("%.lua$") then
            local relative = trimmed:gsub("\\", "/")
            local fullPath = baseDir ~= "" and joinPath(baseDir, relative) or relative
            local chunk, err = loadfile(fullPath)
            assert(chunk, "Failed to load '" .. fullPath .. "': " .. tostring(err))
            chunk()
            loaded[#loaded + 1] = fullPath
        end
    end

    return loaded
end

-- Create a mock WoW frame; invalidEvents (string or map) raises an error in RegisterEvent
helper.newMockFrame = function(invalidEvents)
    local invalid = {}
    if type(invalidEvents) == "string" then
        invalid[invalidEvents] = true
    elseif type(invalidEvents) == "table" then
        for key, value in pairs(invalidEvents) do
            invalid[key] = value
        end
    end

    local frame = {
        events = {},
        scripts = {},
        invalidEvents = invalid
    }

    frame.RegisterEvent = function(self, event)
        if self.invalidEvents[event] then
            error("Invalid WoW event: " .. tostring(event), 2)
        end
        self.events[event] = true
    end

    frame.UnregisterEvent = function(self, event)
        self.events[event] = nil
    end

    frame.SetScript = function(self, name, handler)
        self.scripts[name] = handler
    end

    return frame
end

return helper
