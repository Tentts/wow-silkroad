# SilkRoad 0.7.14

## Fixed

- **Recipe costs no longer use vendors you can't always buy from.** A reagent a merchant
  sells only in limited stock, or only an event vendor sells (the Darkmoon Faire, holiday
  merchants), was priced as if vendors always had it. Costs now take a vendor price only
  when a merchant was seen selling the reagent with unlimited stock, or when it's a common
  trade good sold by many vendors; otherwise they use the auction house price.
- Event vendors' prices are no longer recorded when you open their window.
