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
case "$1" in
  is-active) [[ -e $mode_fixture/active ]] ;;
  is-enabled)
    if [[ -e $mode_fixture/enabled ]]; then
      printf '%s\n' enabled
    else
      printf '%s\n' static
    fi
    ;;
  is-failed) exit 1 ;;
  enable)
    touch "$mode_fixture/active" "$mode_fixture/enabled"
    # Simulate a theme write after the watcher signals readiness.
    printf '%s\n' '{"BrowserThemeColor":"#1a1b26","BrowserColorScheme":"device"}' \
      > "$mode_fixture/policies/managed/color.json"
    ;;
  disable) rm -- "$mode_fixture/active" "$mode_fixture/enabled" ;;
  *) exit 2 ;;
esac
MOCK
cat > "$fixture/bin/sudo" <<'MOCK'
#!/usr/bin/bash
case "$1" in
  -v) ;;
  systemctl) exec "$@" ;;
  "$mode_fixture/policy-helper")
    [[ $2 == restore ]] && touch "$mode_fixture/policies/managed/color.json"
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
touch "$fixture/enabled"
[[ $(run_cli status) == error ]]
rm -- "$fixture/enabled"

output=$(run_cli chrome)
[[ $output == *chrome://restart*chrome://settings/appearance*chrome://settings/manageProfile* ]]
[[ $(run_cli status) == chrome && -e $fixture/policies/managed/color.json ]]
printf '%s\n' 'A write after watcher readiness leaves Chrome mode active.'

rm -- "$fixture/policies/managed/color.json"
[[ $(run_cli omarchy) == 'Chrome follows the Omarchy theme.' ]]
[[ $(run_cli status) == omarchy && -e $fixture/policies/managed/color.json ]]
printf '%s\n' 'Switching back to Omarchy mode restores its policy.'
