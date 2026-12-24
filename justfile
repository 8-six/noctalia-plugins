set minimum-version := '1.59.0'
set default-script
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']
set lazy
set default-list

alias c := check
alias t := test

luau := require('luau')
luau_lsp := require('luau-lsp')
python := require('python3')
selene := require('selene')
stylua := require('stylua')
nox := justfile_directory() / '.claude/skills/noctalia-plugins/scripts/nox'

# Run every check that CI runs
[group('check')]
[parallel]
check: fmt-check lint typecheck limits translations test

# Format the code
[group('check')]
fmt:
    {{ stylua }} .
    {{ python }} .tools/check_limits.py --fix $(git ls-files -co --exclude-standard '*.luau' ':!noctalia.d.luau' ':!.tools/host_stub.luau')

# Check the formatting
[group('check')]
fmt-check:
    {{ stylua }} --check .

# Lint with selene
[group('check')]
lint:
    {{ selene }} .

# Check the types in strict mode
[group('check')]
typecheck:
    {{ luau_lsp }} analyze --definitions=@noctalia=noctalia.d.luau --platform=standard \
        --base-luaurc=.luaurc $(git ls-files -co --exclude-standard '*.luau' ':!noctalia.d.luau' ':!.tools/host_stub.luau' ':!.claude/*/tests/*')

# Check function size, complexity and the other limits of the luau-style skill
[group('check')]
limits:
    {{ python }} .tools/check_limits.py $(git ls-files -co --exclude-standard '*.luau' ':!noctalia.d.luau' ':!.tools/host_stub.luau')

# Check that translations match the code and each other
[group('check')]
translations:
    {{ python }} .tools/check_translations.py

# Run the unit tests, all or those of one plugin
[group('check')]
test plugin='*':
    bundle=$(mktemp --suffix=.luau)
    trap 'rm -f "$bundle"' EXIT
    failed=0
    for file in {{ plugin }}/tests/*_test.luau; do
        {{ python }} .tools/bundle.py "$file" >"$bundle"
        printf '%s: ' "$file"
        {{ luau }} "$bundle" || failed=1
    done
    exit "$failed"

# Start a plugin in a headless Noctalia (see `nox help` in the skill)
[group('run')]
up plugin scenario='':
    {{ quote(nox) }} up {{ quote(plugin) }} {{ quote(scenario) }}

# Run a nox command: just nox shot, just nox click 100 200
[group('run')]
[no-exit-message]
nox *args:
    {{ quote(nox) }} {{ args }}

# Create a plugin from the template
[arg('name', pattern='[a-z0-9][a-z0-9._-]*')]
[group('run')]
new name:
    .claude/skills/noctalia-plugins/scripts/new-plugin {{ name }}

# Rebuild catalog.toml (CI does this on every push to main)
[group('release')]
catalog:
    {{ python }} .github/scripts/update-catalog.py
