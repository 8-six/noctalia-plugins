set minimum-version := '1.59.0'

set lazy

set default-list
set default-script

set script-interpreter := ['bash', '-euo', 'pipefail']

dprint := require("dprint")
luau := require("luau")
luau_lsp := require("luau-lsp")
python := require("python3")
selene := require("selene")

skill := justfile_directory() / '.agents/skills/noctalia-plugins'
luau_files := `git ls-files -co --exclude-standard '*.luau' ':!noctalia.d.luau' ':!.tools/host_stub.luau' | tr '\n' ' '`

# Run everything that CI runs
[parallel]
check: fmt-check lint types limits translations test

# Format the files, and add the blank lines of the luau-style skill
fmt:
    {{ dprint }} fmt
    {{ python }} .tools/check_limits.py --fix {{ luau_files }}

# Check the format
fmt-check:
    {{ dprint }} check

# Check the limits of the luau-style skill
limits:
    {{ python }} .tools/check_limits.py {{ luau_files }}

# Lint the Luau code
lint:
    {{ selene }} .

# Create a plugin from the template
new name:
    {{ quote(skill / 'scripts/new-plugin') }} {{ quote(name) }}

# Run a nox command, such as `just nox click 100 200`
[no-exit-message]
[positional-arguments]
nox *args:
    {{ quote(skill / 'scripts/nox') }} "$@"

# Run the unit tests of one plugin, or of all
test plugin='*':
    bundle="$(mktemp --suffix=.luau)"
    trap 'rm -f "$bundle"' EXIT

    failed=0
    for file in {{ plugin }}/tests/*_test.luau; do
        {{ python }} .tools/bundle.py "$file" > "$bundle"
        printf '%s: ' "$file"
        {{ luau }} "$bundle" || failed=1
    done
    exit "$failed"

# Compare the translations with the code and with each other
translations:
    {{ python }} .tools/check_translations.py

# Check the types
types:
    {{ luau_lsp }} analyze --definitions=@noctalia=noctalia.d.luau --platform=standard --base-luaurc=.luaurc \
        $(git ls-files -co --exclude-standard '*.luau' ':!noctalia.d.luau' ':!.tools/host_stub.luau' ':!.agents/*/tests/*')

# Start a plugin in a headless Noctalia
up plugin scenario='': (nox 'up' plugin scenario)
