#!/usr/bin/bash
set -euo pipefail

project_dir=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export policy_race_fixture=$fixture

mkdir "$fixture/managed"
policy=$fixture/managed/color.json
held=$fixture/.use-chrome-theme/color.json
backup=$fixture/use-chrome-theme-backup.json

# Run the actual helper against a temporary policy tree. Replace mv only to
# control when another writer swaps the file.
sed -e "s|^policy_root=.*|policy_root=$fixture|" \
  -e "s|/usr/bin/mv|$fixture/mv|" \
  "$project_dir/src/use-chrome-theme-policy" > "$fixture/controller"
cat > "$fixture/mv" <<'MOCK'
#!/usr/bin/bash
set -euo pipefail
policy=$policy_race_fixture/managed/color.json
held=$policy_race_fixture/.use-chrome-theme/color.json
source=${@: -2:1}
destination=${@: -1}
if [[ $source == "$policy" && $destination == "$held" &&
      -f $policy_race_fixture/replace_before_capture ]]; then
  /usr/bin/mv -fT -- "$policy_race_fixture/replace_before_capture" "$policy"
elif [[ $source == "$held" && $destination == "$policy" &&
        -f $policy_race_fixture/replace_before_restore ]]; then
  /usr/bin/mv -fT -- "$policy_race_fixture/replace_before_restore" "$policy"
fi
exec /usr/bin/mv "$@"
MOCK
chmod +x "$fixture/mv"

printf '%s\n' '{"BrowserThemeColor":"#1a1b26","BrowserColorScheme":"device"}' > "$fixture/theme"
printf '%s\n' '{"HomepageLocation":"https://example.org"}' > "$fixture/foreign"
printf '%s\n' '{"HomepageLocation":"https://example.com"}' > "$fixture/newer"

cp -- "$fixture/theme" "$policy"
bash "$fixture/controller" capture
cmp "$backup" "$fixture/theme"
[[ ! -e $policy ]]
bash "$fixture/controller" restore
cmp "$policy" "$fixture/theme"
[[ ! -e $backup ]]

cp -- "$fixture/foreign" "$policy"
bash "$fixture/controller" capture
cmp "$policy" "$fixture/foreign"
[[ ! -e $held ]]

cp -- "$fixture/theme" "$policy"
cp -- "$fixture/theme" "$backup"
cp -- "$fixture/foreign" "$fixture/replace_before_capture"
bash "$fixture/controller" capture
cmp "$policy" "$fixture/foreign"
cmp "$backup" "$fixture/theme"
[[ ! -e $held ]]

cp -- "$fixture/theme" "$policy"
ln -s -- "$fixture/foreign" "$fixture/replace_before_capture"
bash "$fixture/controller" capture
[[ -L $policy && $(readlink -- "$policy") == "$fixture/foreign" ]]
cmp "$backup" "$fixture/theme"
[[ ! -e $held ]]

mv -- "$policy" "$fixture/restored-symlink"
cp -- "$fixture/theme" "$policy"
cp -- "$fixture/foreign" "$fixture/replace_before_capture"
cp -- "$fixture/newer" "$fixture/replace_before_restore"
if bash "$fixture/controller" capture 2>"$fixture/restore-error"; then
  printf '%s\n' 'Expected a failed restore when a newer policy exists.' >&2
  exit 1
fi
cmp "$policy" "$fixture/newer"
cmp "$held" "$fixture/foreign"
cmp "$backup" "$fixture/theme"
mv -- "$policy" "$fixture/preserved-newer"
bash "$fixture/controller" restore
cmp "$policy" "$fixture/foreign"
[[ ! -e $held ]]

mv -- "$policy" "$fixture/recovered-foreign"
cp -- "$fixture/theme" "$held"
bash "$fixture/controller" capture
cmp "$backup" "$fixture/theme"
[[ ! -e $held && ! -e $policy ]]

printf '%s\n' 'Policy capture, rollback, and interrupted-run recovery passed.'
