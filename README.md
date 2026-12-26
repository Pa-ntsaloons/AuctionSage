# Auction Sage

A simple auction house addon for World of Warcraft: Forever. It scans prices, shows them on item tooltips, and adds tabs to the auction house to search and buy, sell from your bags, and manage your auctions.

## Scanning

**Scan prices** sits in the auction house's title bar. Blizzard allows one
scan every 15 minutes, and the button counts down until the next. While it
scans, a panel beside the window shows the step it's on and how far it is. Addons
that use LibAHPrices (Profession Sage, Farming Sage, Bobber Buddy) have a scan
button of their own, which only shows when you set one of them to its built-in
scanner. On Automatic they use Auction Sage's prices.

If a market looks wrong, use `/asage scan ruleset normal|pvp|rp|rppvp`.

## Searching and buying

Auction Sage adds **Sage Buy**, **Sage Sell** and **Sage Auctions** tabs after the
auction house's own tabs (`/asage` opens or leaves them). The tabs lie over
Blizzard's view without changing it: an addon that changes it stops you using
items from your bags until `/reload`.

Sage Buy is laid out like Blizzard's Buy tab: its categories on the left, and
the search box, **Filter** and **Search** on top. Picking an item opens a buy
box on the right; its X gives the room back to the list. Four pages share it,
listed under the categories:

- **Browse**: pick a category, type part of a name, or both, then click
  **Search**. Filter has level, item level, price each, exact name, usable by
  you, rarity, and **Deals**: only what's under a share of market value (80%
  unless you change it).
- **Lists**: saved searches with a quantity. Make your own, take them from
  Profession Sage (its shopping list buttons send here when Auction Sage is
  installed), or use Auctionator's lists. **Check prices** gives the cost of
  everything left to buy. Click an item and the quantity is filled in. Buy it,
  and the next item comes up. **Import** and **Export** use Auctionator's text.
- **Vendor profit**: items listed for less than a vendor pays for them.
- **Disenchant**: gear listed for less than its disenchanting materials are
  worth at market value. Item tooltips show the disenchant value too.

Searches that find bags get a **Slots** column, biggest first.

Click any heading, here or on the other tabs, to sort by it, and again to
reverse it.

The categories and Filter work on Vendor profit and Disenchant too. They work from your last full scan (or shared
prices), because the auction house can't search by profit. Picking an item
checks its live listings, updates the row (**gone** if the cheap ones have sold
since the scan), and fills in how many are under the value. The game
only sends item details when asked, a few hundred a second, so the first
search after a patch takes a while; Auction Sage keeps what it learns.

- Every purchase takes two clicks. **Buy** asks the server for the exact price,
  then a window shows the total, and nothing is spent until you confirm. It
  warns you if the price went up since you searched, if it's far over market
  value, if unit prices vary a lot, or if there's no profit left.
- If the game won't let an addon buy, Auction Sage notices and stops trying.
  **Find in Buy tab** searches for the item in Blizzard's own Buy tab.
- Items that stack are bought by quantity. Others, like gear, one auction at a
  time, cheapest first.

## Selling

**Sage Sell** lists everything in your bags the auction house takes, one row per
kind of item, with its lowest price from your scan, what a vendor pays, and
the total. Gray items are hidden unless you tick **Gray items**. Click one and
the sell box checks the live price and suggests a copper under the cheapest
auction that isn't yours (or the same as yours, if yours is cheapest).
**Market value** uses your scan's instead. It shows the deposit and what you
get after Blizzard's 5%, and asks first if a vendor pays more or the price is
under half the market value. In the list, a green **Vendor** price means a
vendor pays more than you'd get at the auction house.

Right-click an item (or pick it and click **Block item**) to keep it off the
list, like gear you use, a fishing pole or food. Tick **Blocked items** to see
those again and unblock them. Each character has their own.

## Your auctions

**Sage Auctions** lists your auctions with time left, what the sold ones brought
in, and what the rest would (both after the 5% cut; hover for before). **Check prices** looks up
each item's cheapest auction that isn't yours and marks yours **Undercut** or
**Lowest**; before that, your scan marks what's **Maybe undercut**. **Cancel**
cancels the one you picked, after asking; shift-click one to cancel it without
being asked. **Cancel undercut** checks live prices first, then cancels one
undercut auction for each click, as the game wants.

The game only lets addons post, buy and cancel straight from a click, and can
still refuse. If it refuses a cancel, the button becomes **Blizzard's list**,
which uncovers Blizzard's own view so you can cancel in its Auctions tab.

## Settings

The **Settings** button at the bottom left of the Sage tabs (or `/asage settings`):

- **When the auction house opens, show**: the page you had open last time,
  Blizzard's Buy tab, Sage Buy, Sage Sell or Sage Auctions. Blizzard's own Sell and
  Auctions tabs can't be picked: switching Blizzard's tabs from an addon stops
  you using items from your bags.
- **Scan prices when the auction house opens**, but not if that auction house
  was scanned in the last 30 minutes (or however many you set; at least 15,
  Blizzard's limit).

## Disenchanting values

By the item's required level: dust, essence, shard and crystal per level band.
Uncommon armor gives 75% dust, 20% essence; uncommon weapons the other way
round; either gives a shard 5% of the time. Rare gear gives a shard, epic gear
a shard up to level 50 and a Nexus Crystal above. Counts are the middle of
each range (1-2 counts as 1.5), and one shard or crystal. Materials are
priced at their market value. With Auctionator on, its figure is shown too.

## For other addons

`AuctionSageAPI.GetPrice(itemID)` gives the lowest buyout,
`GetMarketValue(itemID)` the market value, and
`CreateShoppingList(name, { { item = itemID, count = n } })` makes a list.
Profession Sage, Farming Sage and Bobber Buddy use Auction Sage's prices first
when it's installed, and hide their own Scan prices button.

## How prices are chosen

- **Lowest**: cheapest buyout for one.
- **Market value**: average of the cheapest 15% of what's listed.
- Gear with random suffixes is priced as one item ("any suffix").

## Commands

| Command | What it does |
|---|---|
| `/asage` | Opens or leaves the tabs at the auction house |
| `/asage settings` | Opens the settings |
| `/asage scan` | Scans prices. With an item link, shows that item's price |
| `/asage price` | Shows how old your prices are |
| `/asage price ruleset normal`, `pvp`, `rp`, `rppvp`, `hardcore` or `auto` | Fixes a wrong ruleset |

`/auctionsage` works too.

## Known limits

- Scans are saved when you log out or `/reload`, like all addon data.
- Blizzard allows one full scan every 15 minutes.
- Auctionator's shopping lists can be bought from here but changed only in Auctionator.

## Building a release

`powershell -ExecutionPolicy Bypass -File .\build.ps1` writes `releases\AuctionSage-<version>.zip`. Tests: `pip install lupa`, then `python tools/test.py` (it also tests AuctionSage_Share, which isn't published yet, in a folder beside this one).
