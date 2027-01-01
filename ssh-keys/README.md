# SSH keys

The right SSH key of 1Password for each GitHub account, organization and domain, with the name, the e-mail and the
signature that belong to it.

![The accounts, the recent uses, an address and an account that is edited](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/ssh-keys` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

- `1password`, with the SSH agent turned on in **Settings → Developer**. It shares only the Personal vault by default;
  others go in `~/.config/1Password/ssh/agent.toml`.
- `git` 2.36 or later, and `ssh`, `ssh-add` and `ssh-keygen` of OpenSSH.
- `xdg-open`, for the links, and `gdbus`, to show a file in the file manager.
- `api.github.com` and `avatars.githubusercontent.com`, for the photos and to tell an account from an organization. Without
  them the cards have letters.

The keys have to be in 1Password already, and those that log in or sign have to be known to the site. The plugin only
reads public keys.

## Usage

Add `status` in **Settings → Bar**. The icon is faint while there are no accounts and red when 1Password does not answer.
A click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/ssh-keys:panel
```

- Each card is an account: a name and an e-mail for the commits, a key that logs in, one that signs, and the addresses
  that it is used for. An address is an account, an organization, a repository or a whole domain, and the longest one wins.
- A click on a key copies its public part, and one on an address opens the site.
- **Test** logs in with the key. The card keeps the result, and says so when the site knows that key by the name of another
  account. The window of 1Password may close the panel; then a notification has the result.
- **Address** gives one more to the account. Paste any URL there.
- The gear decides what happens to a repository without a rule: your own configuration stays, an account is used, or
  commits are blocked.
- **Recent**, in the gear, has what the keys were used for. A repository that no account has can get its rule there.

After that, `git clone`, `git push` and `git commit` need nothing more, with remotes of HTTPS as well as of SSH.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `agent_socket` | `string` | `~/.1password/agent.sock` | The socket of the SSH agent. |
| `show_photos` | `bool` | `true` | The photos of the profiles on GitHub, in place of the letters. |
| `uses_in_cards` | `int` | `0` | How many of its last uses an open card has, 0 to 6. |
| `times_in_cards` | `bool` | `false` | When each account was used last, at the end of its card. |
| `last_use` | `bool` | `false` | A large block with the last use above the cards. |
| `recent_uses` | `int` | `0` | How many recent uses there are below the cards, 0 to 8. |
| `open_card` | `select` | `last` | The card that is open at first: the one used `last`, the `first` one or `none`. |
| `card_fill` | `select` | `tinted` | Cards are `tinted` with the color of the account, have only its `outline`, or are `plain`. |
| `color_last_use` | `color` | `primary` | The large block with the last use. |
| `glyph_login` | `glyph` | `key` | A key that logs in. |
| `glyph_signature` | `glyph` | `writing-sign` | A key that signs. |
| `glyph_user` | `glyph` | `user` | An account on GitHub. |
| `glyph_organization` | `glyph` | `building` | An organization. |
| `glyph_repository` | `glyph` | `git-branch` | A repository. |
| `glyph_host` | `glyph` | `world` | A domain. |
| `glyph_history` | `glyph` | `history` | The recent uses. |
| `glyph_no_rule` | `glyph` | `shield-lock` | An address without a rule. |

Each account has its own color, letters and icon, and may hide its photo, in **Edit**. Each `status` on a bar has:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `glyph` | `glyph` | `key` | The icon. |
| `color` | `color` | `on_surface` | Its color while everything works. |
| `color_problem` | `color` | `error` | Its color when 1Password does not answer. |
| `always_show` | `bool` | `true` | Keeps the icon when there is no problem. |

## IPC

```sh
noctalia msg plugin 8-six/ssh-keys:service all refresh
```

## Notes

- Everything for git and SSH is in the folder of the plugin. Your own files get one line each: an `Include` at the top of
  `~/.ssh/config`, and an `[include]` at the end of `~/.gitconfig`, where it counts over what is above it. A copy of both
  from before is in the `backup` folder of the plugin. The lines go away with the last account, with the switch in the
  gear, and when the plugin is disabled.
- `git remote -v` shows a name such as `acme.github.com.noctalia`, which is how SSH knows the account. The configuration of
  the repository keeps the address that you gave.
- git compares the letters of an address as they are. A rule counts as it was written and in small letters.
- The uses are recorded by git and SSH themselves, only on this computer: the time, the account and the repository or
  host. What else runs over SSH is never part of it. The gear turns this off.
- GitHub only gets the names in your addresses and the one of each account, without a token, and once a week.
- In `apx` and Distrobox it works as on the host, since they share the home; `git` and `ssh` have to be installed there.
- A key in a `Host *` of your own is still tried, after the one of the account.
- The agent does not tell whether 1Password is locked. It asks you to unlock it when a key is used.
