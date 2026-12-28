set minimum-version := '1.59.0'

set lazy

set default-list
set default-script

set script-interpreter := ['bash', '-euo', 'pipefail']

dprint := require("dprint")
go := require("go")
golangci_lint := require("golangci-lint")
luau := require("luau")
luau_lsp := require("luau-lsp")
python := require("python3")
selene := require("selene")

skill := justfile_directory() / '.agents/skills/noctalia-plugins'

# Check everything but the Go code
[parallel]
check: fmt-check lint types translations test shared-check prebuild-check

# Check the Go code, as CI does
[working-directory('headphones/headphonesd')]
check-go:
    {{ golangci_lint }} fmt --diff
    {{ golangci_lint }} run
    {{ go }} test -race -shuffle=on ./...
    {{ go }} run golang.org/x/vuln/cmd/govulncheck@v1.11.0 ./...

# Build the headphonesd that comes with the plugin, for those without Go. Its licenses ask to come along
[working-directory('headphones')]
prebuild:
    mkdir -p prebuilt
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 {{ go }} build -C headphonesd -trimpath -buildvcs=false -ldflags='-s -w' \
        -o ../prebuilt/headphonesd-x86_64 .
    chmod 644 prebuilt/headphonesd-x86_64
    gzip -9nf prebuilt/headphonesd-x86_64
    bash install.sh > prebuilt/source

    {
        printf '== Go\n\n'
        cat "$({{ go }} env GOROOT)/LICENSE"
        {{ go }} list -C headphonesd -deps -f '{{{{with .Module}}{{{{if not .Main}}{{{{.Path}} {{{{.Dir}}{{{{end}}{{{{end}}' . \
            | sort -u | while read -r path folder; do
            [[ -n $path ]] || continue
            printf '\n\n== %s\n\n' "$path"
            cat "$folder"/LICENSE*
        done
    } > prebuilt/LICENSES.txt

# Compare the headphonesd that comes with the plugin with its source
[working-directory('headphones')]
prebuild-check:
    [[ $(bash install.sh) == "$(cat prebuilt/source)" ]] || { echo 'run `just prebuild`' >&2; exit 1; }

# Format the files
fmt:
    {{ dprint }} fmt

# Check the format
fmt-check:
    {{ dprint }} check

# Lint the Luau code
lint:
    {{ selene }} .

# Update the copies of `shared/` in the plugins: Noctalia installs only the folder of a plugin
shared:
    for copy in */shared/*.luau; do
        cp "shared/${copy##*/}" "$copy"
    done

# Compare those copies with `shared/`
shared-check:
    for copy in */shared/*.luau; do
        diff "shared/${copy##*/}" "$copy" || { echo 'run `just shared`' >&2; exit 1; }
    done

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
