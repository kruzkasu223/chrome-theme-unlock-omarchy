# Chrome Theme Unlock

Keep your Chrome theme when Omarchy changes.

Choose **Use Chrome's Theme** to set your own colors or install a Chrome Web Store theme. Choose **Follow Omarchy Theme** to sync Chrome with your desktop again.

![Chrome Theme Unlock cover with two overlapping glass browser tabs](preview.png)

## Requirements

- Omarchy with Google Chrome installed. Tested on Omarchy 4.6.1.
- Bash, systemd, `jq`, `inotify-tools` (included by Omarchy), and `sudo` access.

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

2. Choose **Use Chrome's Theme** or **Follow Omarchy Theme**. Switching modes opens a terminal and asks for administrator authentication. The first time you select **Use Chrome's Theme**, the utility installs and enables its systemd watcher.
3. After choosing **Use Chrome's Theme**, restart Chrome with `chrome://restart` or quit and reopen it. When following Omarchy, restart if Chrome still shows the previous colors. The utility asks running Chrome to reload its policies automatically.
4. If you chose **Use Chrome's Theme**, pick a theme color at `chrome://settings/appearance` or `chrome://settings/manageProfile`. You can also install a theme from the Chrome Web Store.

### Add the Appearance menu shortcut

After installing the plugin, add the three entries from [the menu fragment](src/omarchy-menu.jsonc) to the top-level object in `~/.config/omarchy/extensions/omarchy-menu.jsonc`. If that file does not exist, copy the fragment there as the whole file. Run `omarchy menu refresh` after saving. The shortcut and the picker use the same installed controller.

Search for **Chrome Theme** in the Omarchy menu, open **Appearance → Chrome Theme**, or run `omarchy menu summon chrome-theme`. A checkmark shows the active theme mode.

### Use the terminal

Run the controller from the project directory or from the installed plugin directory under `~/.config/omarchy/plugins`. After switching, follow the [restart and theme steps](#use) above.

| Action | Command |
| --- | --- |
| Use Chrome's theme | `./src/use-chrome-theme chrome` |
| Follow Omarchy Theme | `./src/use-chrome-theme omarchy` |
| Show the active mode | `./src/use-chrome-theme status` |

If Chrome mode is already active when you update the plugin, run `./src/use-chrome-theme chrome` from the updated checkout to refresh the installed service.

## How it works

Omarchy generates the Chrome theme policy at `/etc/opt/chrome/policies/managed/color.json`. While Chrome controls its own theme, a systemd service keeps an inotify subscription open while it processes each write. This lets it catch another theme write during capture. The listener blocks while idle and does not poll. The policy can briefly reappear while a desktop theme is being applied.

The watcher runs with systemd restrictions that hide home directories, isolate its network, and drop all Linux capabilities. Its writable policy directory is `/etc/opt/chrome/policies`.

The service checks whether the file matches the policy Omarchy generates. It then uses an atomic rename to move the candidate into a private directory and validates the file it moved. If it matches, the service archives it at `/etc/opt/chrome/policies/use-chrome-theme-backup.json`, outside the managed policy directory. If it does not match, the service restores it without overwriting a newer policy.

**Follow Omarchy Theme** disables the watcher and restores the saved policy. If the backup is missing, the utility can ask Omarchy to regenerate the current policy. Other policies can still cause Chrome to display **Managed by your organization**.

Switching modes stops and disables any active or enabled `use-chrome-theme.path` watcher left by a pre-release build.

## Troubleshooting

If the Chrome appearance controls are still locked after restarting in **Use Chrome's Theme** mode, open `chrome://policy`, click **Reload policies**, and check that `BrowserThemeColor` is unset.

Check the watcher and its service log if Chrome theme mode fails to activate or the policy keeps returning.

```sh
systemctl status use-chrome-theme.service
journalctl -u use-chrome-theme.service -n 20 --no-pager
```

If systemd reports a start limit, select **Use Chrome's Theme** again to clear the failure and restart the watcher.

If a newer file prevents the service from restoring an unexpected policy, the service logs the path where it kept the captured file. Inspect both files before deciding which policy belongs in the managed policy directory.

## Uninstall

1. Choose **Follow Omarchy Theme** or run `./src/use-chrome-theme omarchy` from the project directory. This stops the watcher and restores the Omarchy theme policy.
2. Remove the installed systemd service and policy helper, then reload systemd.

   ```sh
   sudo rm -f -- /etc/systemd/system/use-chrome-theme.service \
     /usr/local/libexec/use-chrome-theme-policy
   sudo systemctl daemon-reload
   ```

3. Run `omarchy plugin remove io.github.kruzkasu223.chrome-theme-unlock` to remove the shell plugin.
4. If you added the Appearance shortcut, remove the three Chrome Theme entries from `~/.config/omarchy/extensions/omarchy-menu.jsonc` and run `omarchy menu refresh`.

After Chrome resumes following Omarchy, you can remove any saved policy at `/etc/opt/chrome/policies/use-chrome-theme-backup.json` and use `sudo rmdir /etc/opt/chrome/policies/.use-chrome-theme` to remove the staging directory if it exists and is empty.

## License

[MIT](LICENSE)
