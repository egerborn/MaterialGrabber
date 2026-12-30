![Material Grabber for Project Ebonhold. A bank chest and an adventurer's pack filled with crafting reagents.](docs/banner.jpg)

# Material Grabber

Material Grabber is a profession addon for **Project Ebonhold (WoW 3.3.5a)**. Select a recipe and click **Grab materials** to move the reagents you still need from your banks into your bags. A popup confirms the withdrawal or lists each remaining shortage.

**[Download the addon](https://github.com/egerborn/MaterialGrabber/releases/latest)** · [Report a problem](https://github.com/egerborn/MaterialGrabber/issues/new)

## Install

1. Download **MaterialGrabber-1.1.2.zip** from the release page.
2. Extract the **MaterialGrabber** folder into `Interface\AddOns`. Check that `Interface\AddOns\MaterialGrabber\MaterialGrabber.toc` exists.
3. Start the game, or run `/reload` if you are replacing an installed copy.

## Grab recipe materials

1. Open a profession and select a recipe.
2. Set the craft quantity in the profession window. Recipes without a quantity field use one craft, and `/mg crafts 5` can request a batch.
3. Click **Grab materials**. The addon counts the reagents already in your bags and checks **Personal Bank → Extended Bank → Warband Bank** until the recipe is covered.
4. Read the popup for the total moved and any items still short.

Open a bank before grabbing materials, or unlock **Toolbelt Bank** so the addon can request a bank session for you. Personal Bank stacks can be split. For an oversized Extended or Warband Bank stack, the addon keeps the needed amount and returns the surplus to the same bank slot. This requires temporary bag space. The popup reports any return the addon could not confirm.

## Commands

| Command | Action |
| --- | --- |
| `/mg` | Grab materials for the selected recipe. |
| `/mg crafts 5` | Grab materials for five crafts of the selected recipe. |
| `/mg 33470 20` | Withdraw twenty Frostweave Cloth by item ID. |
| `/mg <item link> <amount>` | Withdraw a specific amount using a linked item. |

**/materialgrabber** is also available.

When reporting a problem, include the profession, recipe, craft count, bank used, and the popup text.

[Changelog](CHANGELOG.md) · [Ebon Grid](https://github.com/egerborn/EbonGrid)
