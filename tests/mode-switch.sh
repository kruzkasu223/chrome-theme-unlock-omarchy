#!/usr/bin/bash
set -euo pipefail

project_dir=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export mode_fixture=$fixture
export XDG_RUNTIME_DIR=$fixture/runtime
export PATH=$fixture/bin:$PATH

mkdir -p "$fixture"/{bin,units,runtime,policies/managed}
cp -- "$project_dir/src/"{use-chrome-theme.service,use-chrome-theme-policy} "$fixture/"
cp -- "$fixture/use-chrome-theme.service" "$fixture/units/"
cp -- "$fixture/use-chrome-theme-policy" "$fixture/policy-helper"
sed -e "s|/etc/opt/chrome/policies|$fixture/policies|g" \
  -e "s|/etc/systemd/system|$fixture/units|g" \
  -e "s|/usr/local/libexec/use-chrome-theme-policy|$fixture/policy-helper|g" \
  "$project_dir/src/use-chrome-theme" > "$fixture/controller"

cat > "$fixture/bin/systemctl" <<'MOCK'
#!/usr/bin/bash
set -euo pipefail
printf '%s\n' "$*" >> "$mode_fixture/systemctl-calls"
command=$1
shift
case "$command" in
  is-active)
    [[ $1 != --quiet ]] || shift
    for unit; do
      [[ ! -e $mode_fixture/$unit.active ]] || exit 0
    done
    exit 1
    ;;
  is-enabled)
    result=1
    for unit; do
      if [[ -e $mode_fixture/$unit.enabled ]]; then
        printf '%s\n' enabled
        result=0
      elif [[ -e $mode_fixture/$unit.enabled-runtime ]]; then
        printf '%s\n' enabled-runtime
        result=0
      elif [[ $unit == use-chrome-theme.service ]]; then
        printf '%s\n' static
        result=0
      else
        printf '%s\n' disabled
      fi
    done
    exit "$result"
    ;;
  is-failed) exit 1 ;;
  enable)
    [[ $1 == --now && $2 == use-chrome-theme.service ]]
    [[ ! -e $mode_fixture/use-chrome-theme.path.active &&
      ! -e $mode_fixture/use-chrome-theme.path.enabled &&
      ! -e $mode_fixture/use-chrome-theme.path.enabled-runtime ]]
    touch "$mode_fixture/$2.active" "$mode_fixture/$2.enabled"
    # Simulate a theme write after the watcher signals readiness.
    printf '%s\n' '{"BrowserThemeColor":"#1a1b26","BrowserColorScheme":"device"}' \
      > "$mode_fixture/policies/managed/color.json"
    ;;
  disable)
    enabled_file=enabled
    if [[ $1 == --runtime ]]; then
      enabled_file=enabled-runtime
      shift
    fi
    [[ $1 == --now ]]
    rm -f -- "$mode_fixture/$2.active" "$mode_fixture/$2.$enabled_file"
    ;;
  stop) rm -f -- "$mode_fixture/$1.active" ;;
  *) exit 2 ;;
esac
MOCK
cat > "$fixture/bin/sudo" <<'MOCK'
#!/usr/bin/bash
case "$1" in
  -v) ;;
  systemctl) exec "$@" ;;
  "$mode_fixture/policy-helper")
    [[ $2 == restore && ! -e $mode_fixture/use-chrome-theme.path.active &&
      ! -e $mode_fixture/use-chrome-theme.path.enabled &&
      ! -e $mode_fixture/use-chrome-theme.path.enabled-runtime ]] &&
      touch "$mode_fixture/policies/managed/color.json"
    ;;
  *) exit 2 ;;
esac
MOCK
chmod +x "$fixture/bin/systemctl" "$fixture/bin/sudo"
ln -s /usr/bin/false "$fixture/bin/pgrep"

run_cli() {
  bash "$fixture/controller" "$@"
}

[[ $(run_cli status) == omarchy ]]
touch "$fixture/use-chrome-theme.service.enabled"
[[ $(run_cli status) == error ]]
rm -- "$fixture/use-chrome-theme.service.enabled"

output=$(run_cli chrome)
[[ $output == *chrome://restart*chrome://settings/appearance*chrome://settings/manageProfile* ]]
[[ $(run_cli status) == chrome && -e $fixture/policies/managed/color.json ]]
printf '%s\n' 'A write after watcher readiness leaves Chrome mode active.'

rm -- "$fixture/policies/managed/color.json"
[[ $(run_cli omarchy) == 'Chrome follows the Omarchy theme.' ]]
[[ $(run_cli status) == omarchy && -e $fixture/policies/managed/color.json ]]
printf '%s\n' 'Switching back to Omarchy mode restores its policy.'
if grep -Fq use-chrome-theme.path "$fixture/systemctl-calls"; then
  printf '%s\n' 'A fresh install should skip legacy watcher cleanup.' >&2
  exit 1
fi

legacy=use-chrome-theme.path
touch "$fixture/units/$legacy" "$fixture/$legacy.enabled" "$fixture/$legacy.active"
[[ $(run_cli status) == chrome ]]
rm -- "$fixture/policies/managed/color.json"
[[ $(run_cli omarchy) == 'Chrome follows the Omarchy theme.' ]]
[[ ! -e $fixture/$legacy.active && ! -e $fixture/$legacy.enabled ]]
[[ $(run_cli status) == omarchy && -e $fixture/policies/managed/color.json ]]
printf '%s\n' 'Omarchy mode retires the legacy watcher before restoring its policy.'

touch "$fixture/$legacy.enabled" "$fixture/$legacy.enabled-runtime"
[[ $(run_cli status) == error ]]
run_cli chrome > /dev/null
[[ ! -e $fixture/$legacy.active && ! -e $fixture/$legacy.enabled &&
   ! -e $fixture/$legacy.enabled-runtime && $(run_cli status) == chrome ]]
printf '%s\n' 'Chrome mode clears persistent and runtime legacy enablement before starting the service.'
