describe("CogineLoadout.toc", function()
    local contents

    setup(function()
        local file = assert(io.open("CogineLoadout.toc", "r"))
        contents = file:read("*a")
        file:close()
    end)

    local function tocFiles()
        local files = {}
        for line in contents:gmatch("[^\r\n]+") do
            local trimmed = line:match("^%s*(.-)%s*$")
            if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:match("%.lua$") then
                files[#files + 1] = trimmed
            end
        end
        return files
    end

    local function readSource(tocPath)
        local path = tocPath:gsub("\\", "/")
        local file = assert(io.open(path, "r"), "Missing file listed in TOC: " .. path)
        local source = file:read("*a")
        file:close()
        return source
    end

    it("should list main.lua last and reference files that exist.", function()
        assert.is_truthy(contents:find("\nmain.lua\n", 1, true), "main.lua missing from CogineLoadout.toc")

        local files = tocFiles()
        assert.is_true(#files > 0)
        assert.equals("main.lua", files[#files])

        for _, path in ipairs(files) do
            local file = io.open(path:gsub("\\", "/"), "r")
            assert.is_not_nil(file, path)
            if file then
                file:close()
            end
        end
    end)

    it("should depend on Cogine and persist CogineLoadoutDB per character.", function()
        assert.is_truthy(contents:find("\n## Dependencies: Cogine\n", 1, true), "Missing Dependencies: Cogine")
        assert.is_truthy(
            contents:find("\n## SavedVariablesPerCharacter: CogineLoadoutDB\n", 1, true),
            "Missing SavedVariablesPerCharacter: CogineLoadoutDB"
        )
    end)

    it("should define addon globals before the files that use them.", function()
        local files = tocFiles()
        local positions = {}
        local defines = {}

        local function definitionOf(codeLine)
            return codeLine:match("^%s*(_?CogineLoadout_%w+)%s*=")
                or codeLine:match("^%s*function%s+(_?CogineLoadout_%w+)")
                or codeLine:match("^%s*(CogineLoadoutDB)%s*=")
        end

        for index, tocPath in ipairs(files) do
            positions[tocPath] = index
            defines[tocPath] = {}

            for codeLine in readSource(tocPath):gmatch("[^\r\n]+") do
                local name = definitionOf(codeLine)
                if name then
                    defines[tocPath][name] = true
                end
            end
        end

        for _, tocPath in ipairs(files) do
            for line in readSource(tocPath):gmatch("[^\r\n]+") do
                if not line:match("^%s*%-%-") then
                    for name in line:gmatch("_?CogineLoadout_%w+") do
                        if not defines[tocPath][name] then
                            for other, set in pairs(defines) do
                                if set[name] then
                                    assert.is_true(
                                        positions[other] < positions[tocPath],
                                        name .. " is defined after its use in " .. tocPath
                                    )
                                end
                            end
                        end
                    end
                    for name in line:gmatch("CogineLoadoutDB") do
                        if not defines[tocPath][name] then
                            for other, set in pairs(defines) do
                                if set[name] then
                                    assert.is_true(
                                        positions[other] < positions[tocPath],
                                        name .. " is defined after its use in " .. tocPath
                                    )
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
end)
