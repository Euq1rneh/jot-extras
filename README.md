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

1. Extract it into the `plugins` folder, next to your `settings.lua`.
2. Add a line for it to `settings.lua`:
   ```lua
   jot.plugin("<plugin_name>")  -- the name of its folder
   ```
3. Run `:source` with the path of your `settings.lua` or dedicated plugin configuration file. `:help <plugin_name>` shows its keys and options.

After you update a plugin, run `:plugin <plugin_name> reload`.

A plugin can read and delete files and start programs, so only install the ones you trust.

### Install the themes

1. Make a `themes` folder next to your `settings.lua` and extract `themes.zip` into it.
2. Add the one you like to `settings.lua`, below the line that loads `colors.lua`:
   ```lua
   jot.theme("themes/<theme_name>.lua")
   ```
3. Run `:source` with the path of your `settings.lua` or dedicated theme configuration file.

To only try a theme, run `:theme` with the path of its file.

## Requirements

Some plugins may require the latest version of [Jot](https://github.com/Euq1rneh/jot/releases/latest)