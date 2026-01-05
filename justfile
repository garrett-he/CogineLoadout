# List the available recipes.
@_default:
    just --list --unsorted

# Run the busted test suite.
test:
    busted

# Check the Lua sources with luacheck.
lint:
    luacheck lib etc main.lua spec

# Run the static analysis and the tests.
check: lint test

# Package the add-on for release.
build:
    wowpack
