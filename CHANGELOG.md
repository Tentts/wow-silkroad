# SilkRoad 0.10.0

## New

- **Income page.** Your gold in a chart, in total or day by day, and what you earned and spent by
  source: loot, quests, mail, auction house, vendors, repairs and more. For one character or all of
  them. The bottom of SilkRoad's window shows the result of this gaming session.
- **Farming sessions.** A small window times your farming and adds up the gold you really receive,
  with your gold per hour and a gold goal. **Show loot** lists what you looted, with vendor and
  auction prices. Start one from the Income page; `/silkroad track` or a key of your choice shows or
  hides the window.
- **Past sessions.** Your last 50 are kept with their zone, time and gold per hour, so you can
  compare places.
- **Seven new translations.** Brazilian Portuguese, simplified and traditional Chinese, French,
  German, Korean and Russian join English and Spanish.

## Good to know

- Looted items don't count as gold until you sell them: their prices in the loot list are only a
  guide. What you spend is shown apart, not taken off.
- A farming session goes on through a `/reload` and pauses when you log out or while you're away (you
  can turn that last one off). Nothing counts while it's paused.
- The gold history starts the first time you log in with this version.
- SilkRoad has only been tested in English. In any other language a notice at login says so: if
  something reads wrong or doesn't work, please tell us on GitHub.

## Fixed

- In languages other than English, the Upgrades page could miss the stats of gear with a random
  suffix ("of the Bear"), or take gear your class can use for gear it can't.
- Searches now ignore upper and lower case in every language, accented and Cyrillic letters included.
- Several wrong or repeated Spanish texts.
