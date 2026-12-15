# maps/ — optional real zone maps for The Road

Drop zone map images here, named by the zone's **UiMapID**, and The Road's
plates will show the real map underneath the drawn route:

```
companion/maps/12.jpg     (Elwynn Forest)
companion/maps/52.jpg     (Westfall)
companion/maps/1411.jpg   (Durotar)
...
```

Then open the companion, click **⚙ Maps & links**, and choose **Local maps
folder**. This is fully local — the images are read from disk beside the page,
and nothing is fetched over the network.

## Why UiMapID, and which images line up

The route is saved in each zone map's own **0..1 coordinates** (the same
projection WoW's World Map uses), so any image that is the **World Map art for
that UiMapID** will line up with the drawn road. A few ways to get them, all
local:

- **World of MapCraft** (github) extracts WoW **World Map** textures and can
  stitch them per zone — the right projection for this overlay. Export one
  composite image per zone and name it `<UiMapID>.jpg`.
- **WoWTools.Minimaps** (github) extracts **minimap** tiles. Those are a
  *different* projection from the World Map, so the route will not line up with
  minimap tiles without a coordinate transform — prefer World Map art.
- Your own client: the World Map textures live in the game files; any ripper
  that keeps the World Map crop works.

If you would rather point at a URL pattern instead of a folder (for a tile host
you run, say), choose **From a URL** in the options and give a template like
`https://host/maps/{mapID}.jpg` — `{mapID}` is replaced with the UiMapID. Note
that a URL source makes a network request per zone (your IP and which zone you
are viewing reach that host); a local folder does not.

This folder is empty by default; the plates are hand-drawn on parchment until
you add maps.
