# SilkRoad 0.7.8

## Changed

- **Recipes with soulbound reagents now have a cost.** Reagents that bind when picked up
  and that no vendor sells (Skin of Shadow for the Persuader, Blood of Heroes, Demonic
  Rune...) can't be bought, so they now count as 0. Before, those recipes showed no Cost,
  Raw cost or profit at all. A lock before the cost marks these recipes; the recipe's
  tooltip and the prices panel in the professions window say the soulbound materials
  count as 0 and that you get them yourself.
- **Buy lists leave soulbound reagents out**, since they can't be bought, and chat names
  them.
