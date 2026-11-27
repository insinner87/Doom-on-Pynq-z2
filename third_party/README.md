# third_party/ — downloaded code and data (not written for this project)

| Folder | What | Source | License |
|---|---|---|---|
| `doomgeneric/` | Doom engine with a 6-function platform interface | https://github.com/ozkl/doomgeneric, commit e257a09 (shallow clone) | GPL-2.0 |
| `freedoom/` | `freedoom1.wad`, `freedoom2.wad` (Freedoom 0.13.0) | https://github.com/freedoom/freedoom/releases/tag/v0.13.0 | BSD-style (see `COPYING.txt`) |

Nothing in these folders was modified. Our platform code lives in `sw/doom/`.

To fetch them again:
```
git clone --depth 1 https://github.com/ozkl/doomgeneric.git third_party/doomgeneric
curl -L -o third_party/freedoom/freedoom-0.13.0.zip \
  https://github.com/freedoom/freedoom/releases/download/v0.13.0/freedoom-0.13.0.zip
unzip -j third_party/freedoom/freedoom-0.13.0.zip "*/freedoom1.wad" -d third_party/freedoom
```
