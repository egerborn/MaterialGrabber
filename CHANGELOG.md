# Changelog

## 1.1.2

- Uses the craft quantity shown in the profession window.
- Returns surplus from oversized stacks to their original Extended or Warband Bank slot.
- Checks for temporary bag space before withdrawing an oversized stack and reports unconfirmed returns.

## 1.1.1

- **Grab materials** always requests one craft. Use `/mg crafts <amount>` to request a batch.
- Skips Extended and Warband Bank stacks larger than the remaining shortage.
- Continues checking other reagents when a transfer is rejected or unconfirmed.

## 1.1.0

- Added **Grab materials** to the profession window.
- Counts reagents in bags and checks Personal, Extended, and Warband Bank for the shortages.
- Uses the profession window's craft quantity. Recipes without a quantity field use one craft.
- Reports successful withdrawals and itemized shortages in a popup.
- Uses Toolbelt Bank when unlocked and bank access is needed.
- Supports exact item quantities with `/mg <item ID or link> <amount>`.
