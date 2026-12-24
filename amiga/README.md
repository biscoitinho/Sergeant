# Sergeant for AmigaOS

The Amiga edition of Sergeant: a keyboard-driven directory navigator and
file manager for a Shell window on AmigaOS 3.x. It is one Ruby script,
`sgt.rb`, which runs on [mruby for AmigaOS](https://github.com/biscoitinho/mruby-amiga).

It is a smaller Sergeant: no curses, gems, preview pane or git on the Amiga,
but the same idea and the same keys. Walk the directories with the cursor
keys, mark files with Space, copy, cut and paste them, delete, rename,
create files and directories, filter, read text files, and run AmigaDOS
commands. `i` shows how full the disk is and what a directory holds.

```
 Sergeant  Leave it to the Sarge!                   v1.1
 Work:mruby                                         3/9
   /                                              parent
   examples/                                       <dir>
   demo.rb                                           628
 * diskreport.rb                                    5.0K
   ...
 1 marked
 Spc mark  c copy  x cut  p paste  d del    m help  q quit
```

## Requirements

- AmigaOS 3.0 or newer, 68020 or better
- mruby for AmigaOS **release 3 or newer** (it needs `Amiga::Console`),
  with `mruby` in your path: from
  [GitHub](https://github.com/biscoitinho/mruby-amiga/releases) or
  Aminet (`dev/lang/mruby.lha`)
- the `Assign` and `Info` commands in `C:` (for the list of volumes and
  assigns, and the disk space)

## Running

```
mruby sgt.rb            ; start in the current directory
mruby sgt.rb Work:      ; or somewhere else
```

A small Shell script saves typing. Copy `sgt.rb` to `S:`, then make a
file `C:sgt` with these two lines and set its script bit
(`Protect C:sgt +s`):

```
.key DIR
mruby S:sgt.rb "<DIR>"
```

Then `sgt` or `sgt Work:` starts it from any Shell. When you quit, sgt
prints the directory you were in.

Or, with no script: an alias in `S:Shell-Startup` (it works in every Shell
opened after that), here with `sgt.rb` kept in `Work:mruby`:

```
Alias sgt mruby Work:mruby/sgt.rb []
```

## Keys

| Key | Does |
|---|---|
| Up / Down, k / j | move |
| Shift+Up / Shift+Down | a page up / down |
| g / G | first / last |
| Enter, Right, l | open a directory, view a text file |
| `/` entry at the top | the parent directory, like `..` elsewhere (at a volume's root: the volume list) |
| Left, h, Backspace | up one directory (from a volume's root: the volume list) |
| v or ~ | volumes and assigns |
| Space | mark / unmark (u unmarks all) |
| c / x | copy / cut the marked items (or the one under the cursor) |
| p | paste them into this directory |
| d, Del | delete the marked items (or the one under the cursor), after a y/n question |
| r | rename |
| n | new empty file or directory (sgt asks which) |
| f | filter this directory by part of the name (Esc or Left clears it) |
| s / S | sizes on or off / total size of the marked items |
| i | info: size, used and free space of the disk, and what the marked items (or the one under the cursor) hold |
| : | run an AmigaDOS command in this directory and see its output |
| R | read the directory and the window size again (after resizing the window) |
| m, ?, Help | the list of keys |
| q, Esc | quit (Esc clears a filter first) |

Marks are kept while you move around, so you can mark files in several
directories and copy them all at once. When a file with the same name is
already there, sgt asks whether to overwrite it, skip it or paste it as a
copy (`name_copy.txt`).

## How it differs from Sergeant on Linux and macOS

- One pane, no preview, no syntax highlighting, no bookmarks, history or
  sessions, no fuzzy search; the viewer shows text files only.
- Amiga keyboards have no Home, End, Page Up or Page Down keys: use
  Shift+cursor keys and g / G.
- Copying is done by sgt itself, so copies get the current date and the
  default protection bits; use `:` with `Copy CLONE` when the date and
  protection bits matter. Moving within one volume is a rename; between
  volumes it copies, then deletes the original.
- Deleting does not ask twice for each file inside a directory, and
  delete-protected files stop the operation with a message.
- Quitting does not change the Shell's current directory (an AmigaDOS
  program cannot hand its directory back to the Shell when it ends).
- sgt leaves the last two columns of the window empty and parks the
  hidden cursor in the top left corner: ViNCEd, the Shell window of many
  setups (PiMiga among them), scrolls sideways to keep the cursor in view
  as soon as it gets near the right edge.
- Colours are the Workbench pens, so sgt follows your palette:
  directories in pen 2 (shine), files in pen 1 (text), marked items
  underlined with a `*`, the bars in pen 1 on pen 2.

## Files

- `sgt.rb` - the whole program
