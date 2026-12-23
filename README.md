# jot-extras

Plugins and themes for the Jot text editor.

Download them from the [latest release](https://github.com/Euq1rneh/jot-extras/releases/latest).
There is one zip for each plugin, and `themes.zip` has all the themes.

## Plugins

| Plugin | What it does | Commands |
|---|---|---|
| `finder` | Finds files by name and text inside files, with a preview | `:find`, `:find grep`, `:find themes` |
| `sidepanel` | A file tree beside the text | `:sidepanel`, `:sidepanel_focus` |

### Install a plugin

1. Unzip it into the `plugins` folder, next to your `settings.lua`.
2. Add a line for it to `settings.lua`:
   ```lua
   jot.plugin(<plugin_name>) --matches the folder name
   ```
3. Restart Jot. `:help finder` shows its keys and options.

A plugin can read and delete files and start programs, so only install the ones you trust.

## Themes

A variety of themes based on some popular themes and others just because

### Install the themes

1. Make a `themes` folder next to your `settings.lua` and unzip `themes.zip` into it.
2. Add the one you like to `settings.lua`, below the line that loads `colors.lua`:
   ```lua
   jot.theme("themes/<theme_name>")
   ```
3. Source the config file.

To try one without restarting, run `:theme` with the path of its file.

## Requirements

Some plugins may require the latest version of [Jot](https://github.com/Euq1rneh/jot/releases/latest)