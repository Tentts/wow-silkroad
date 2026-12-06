# SilkRoad 0.7.11

## New

- **See how old a price is.** A new option in Settings > General, "Show how old tooltip
  prices are", adds a last line to SilkRoad's part of item tooltips with how long ago the
  auction price was collected: *25 min ago*, *1 h 20 min ago*, *3 h ago*. It's off by
  default.
- **Auctionator is recommended.** SilkRoad's own price scanner is a basic one, still in
  alpha: it may get some prices wrong or miss some items. Logging in without Auctionator
  now shows a notice saying so, with a "Don't show this again" box.

## Changed

- **Scan whenever you want.** The auction house scan now works like Auctionator's default
  scan. There's no 15-minute wait any more: if a scan fails, press **Scan now** again
  straight away. Only completed scans are saved and count as your last scan. A scan stops
  if you search in the auction house while it runs, or if you close it. Automatic scans
  still run at most once every 15 minutes.
- Full scans started by other addons, such as Auctionator, are still recorded.
