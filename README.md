# Chrome Theme Unlock

Keep your Chrome theme when Omarchy changes.

Choose **Use Chrome’s Theme** to set your own colors or install a Chrome Web Store theme. Choose **Follow Omarchy Theme** to sync Chrome with your desktop again.

![Chrome Theme Unlock cover with two overlapping glass browser tabs](preview.png)

## Requirements

- Omarchy with Google Chrome installed. Tested on Omarchy 4.6.1.
- Bash, systemd, `jq`, and `sudo` access.

The utility applies to Google Chrome on the machine because Chrome loads its local policy for every profile.

## Install

Install and enable the plugin from its repository.

```sh
omarchy plugin add https://github.com/kruzkasu223/chrome-theme-unlock-omarchy --enable
```

## Use

1. Open the picker from a terminal.

   ```sh
   omarchy shell shell summon io.github.kruzkasu223.chrome-theme-unlock
   ```

2. Choose **Use Chrome’s Theme** or **Follow Omarchy Theme**. Switching modes opens a terminal and asks for administrator authentication. The first time you select **Use Chrome’s Theme**, the utility installs and enables its systemd watcher.
3. If Chrome still shows the old theme, enter `chrome://restart` in its address bar or quit and reopen the browser. The utility asks running Chrome to reload its policies automatically.
4. If you chose **Use Chrome’s Theme**, open a new tab and select **Customize Chrome** to pick your colors or theme.

### Add the Appearance menu shortcut

Run these commands from the project directory.

```sh
install -Dm755 src/use-chrome-theme "$HOME/.config/omarchy/chrome-theme/use-chrome-theme"
install -m644 -t "$HOME/.config/omarchy/chrome-theme" \
  src/use-chrome-theme.path src/use-chrome-theme.service
```

Add the three entries from [the menu fragment](src/omarchy-menu.jsonc) to the top-level object in `~/.config/omarchy/extensions/omarchy-menu.jsonc`. If that file does not exist, copy the fragment there as the whole file. Run `omarchy menu refresh` after saving.

Search for **Chrome Theme** in the Omarchy menu, open **Appearance → Chrome Theme**, or run `omarchy menu summon chrome-theme`.

### Use the terminal

Run the controller from the project directory or from the plugin’s directory under `~/.config/omarchy/plugins`. After switching, restart Chrome if it still shows the old theme.

| Action | Command |
| --- | --- |
| Use Chrome’s theme | `./src/use-chrome-theme chrome` |
| Follow Omarchy’s theme | `./src/use-chrome-theme omarchy` |
| Show the active mode | `./src/use-chrome-theme status` |

## How it works

Omarchy generates Chrome’s theme policy at `/etc/opt/chrome/policies/managed/color.json`. While Chrome controls its own theme, systemd watches that file through Linux filesystem notifications. It does not poll, and the service runs only when it needs to process a policy write. The service checks that the file matches Omarchy’s generated theme policy and moves it to `/etc/opt/chrome/policies/use-chrome-theme-backup.json`, where Chrome does not load it. The watcher runs after Omarchy writes the file, so the policy can briefly reappear while a desktop theme is being applied.

**Follow Omarchy Theme** disables the watcher and restores the saved policy. If the backup is missing, the utility can ask Omarchy to regenerate the current policy. Other policies can still cause Chrome to display **Managed by your organization**.

## Troubleshooting

If Chrome’s appearance controls are still locked after restarting in **Use Chrome’s Theme** mode, open `chrome://policy`, click **Reload policies**, and check that `BrowserThemeColor` is unset.

Check the watcher and its service log if Chrome theme mode fails to activate or the policy keeps returning.

```sh
systemctl status use-chrome-theme.path
journalctl -u use-chrome-theme.service -n 20 --no-pager
```

If systemd reports a start limit, select **Use Chrome’s Theme** again to clear the failure and restart the watcher.

The service skips symbolic links and only moves a policy file matching Omarchy’s expected keys and values. If `color.json` contains additional settings or comes from another source, inspect it before making changes.

## Uninstall

1. Choose **Follow Omarchy Theme** or run `./src/use-chrome-theme omarchy` from the project directory. This stops the watcher and restores Omarchy’s theme policy.
2. Remove the systemd unit files installed by this utility and reload systemd.

   ```sh
   sudo rm -f -- /etc/systemd/system/use-chrome-theme.path \
     /etc/systemd/system/use-chrome-theme.service
   sudo systemctl daemon-reload
   ```

3. Run `omarchy plugin remove io.github.kruzkasu223.chrome-theme-unlock` to remove the shell plugin.
4. If you added the Appearance shortcut, remove the three Chrome Theme entries from `~/.config/omarchy/extensions/omarchy-menu.jsonc`, run `omarchy menu refresh`, and remove the script and two unit source files from `~/.config/omarchy/chrome-theme/`.

If the saved policy remains after Chrome resumes following Omarchy, you can also remove `/etc/opt/chrome/policies/use-chrome-theme-backup.json`.

## License

[MIT](LICENSE)
