# Auction Sage

A simple auction house addon for World of Warcraft: Forever. It scans prices, shows them on item tooltips, and adds tabs to the auction house to search and buy, sell from your bags, and manage your auctions.

## Scanning

**Scan prices** sits in the auction house's title bar. Blizzard allows one
scan every 15 minutes, and the button counts down until the next. That's for your whole account: a scan on one ruleset counts for the others too. While it
scans, a panel beside the window shows the step it's on and how far it is. Addons
that use LibAHPrices (Profession Sage, Farming Sage, Bobber Buddy) have a scan
button of their own, which only shows when you set one of them to its built-in
scanner. On Automatic they use Auction Sage's prices.

A scan takes seconds because it only reads numbers: the server sends every auction at
once, and each has its item, amount and buyout. Many addons also load each item's name and
link before pricing it, which is most of the wait. To see for yourself, scan and then type
`/asage scan check` at the auction house: it goes through everything for sale with the
normal search instead, which takes a minute or two, and says how much of it the scan has and how many lowest prices agree.

If a market looks wrong, use `/asage scan ruleset normal|pvp|rp|rppvp`.

## Searching and buying

Auction Sage adds **Sage Buy**, **Sage Sell** and **Sage Auctions** tabs after the
auction house's own tabs (`/asage` opens or leaves them). The tabs lie over
Blizzard's view without changing it: an addon that changes it stops you using
items from your bags until `/reload`.

Sage Buy is laid out like Blizzard's Buy tab: its categories on the left, and
the search box, **Filter** and **Search** on top. Picking an item opens
its page in place of the list: quantity, unit price, total price and **Buy**,
with everything listed on the right and the ones you'd pay for marked. **Back**
returns to the list. Sellers' names show under Buy. The share of market value
runs from light blue (1%) through green to white (100%), then orange to red
(150% and up). For gear and bags, click a listing to buy that one; of
things that stack the game always sells the cheapest first. Four pages share it, listed under the categories:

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
- **Disenchant**: gear listed for less than its disenchanting materials sell
  for at market value, after Blizzard's 5%. What one item gives is
  luck, so **Chance** says how likely it is to make a profit, and the box on top
  sets the least you accept. At 100% even the worst result makes one, at current
  material prices. Item tooltips show the disenchant value too.

Searches that find bags get a **Slots** column, biggest first.

Click any heading, here or on the other tabs, to sort by it, and again to
reverse it.

The categories and Filter work on Vendor profit and Disenchant too. They work from your last full scan (or shared
prices), because the auction house can't search by profit. Looking an item up anywhere in
Auction Sage saves its new lowest price until the next scan, so tooltips and these
searches use it; market value stays as scanned. Good
deals go fast, so Find then looks up the live prices of the first 50, one by
one: a gray price is still the scan's, and **gone** means the cheap ones have
sold. Picking an item checks it right away and fills in how many are under the value (for
Disenchant, only those within 5% of the cheapest; change that in the settings). The game
only sends item details when asked, a few hundred a second, so the first
search after a patch takes a while; Auction Sage keeps what it learns.

- Every purchase takes two clicks. **Buy** asks the server for the exact price,
  then a window shows the total, and nothing is spent until you confirm. It
  warns you if the price went up since you searched, if it's far over market
  value, if unit prices vary a lot, or if there's no profit left.
- To **bid** on gear and other things that don't stack, type an amount beside
  **Bid**; it starts at the least you can bid. It bids on the marked auction, after
  asking. Ones marked **bid only** have no buyout price. Blizzard's Auctions tab
  lists your bids, under Bids.
- If the game won't let an addon buy, Auction Sage notices and stops trying.
  **Find in Buy tab** searches for the item in Blizzard's own Buy tab.
- Items that stack are bought by quantity. Others, like gear and bags, one at a
  time, cheapest first: the button says **Buy 1 of 3** when you want three.

## Selling

**Sage Sell** shows everything in your bags the auction house takes, as icons
under their category, worth most first. Gray items are hidden unless you tick
**Gray items**. Click one, right-click it in your own bags, or drop it on the
frame at the top, and the form fills in: how many, the price each, how long,
the deposit, the total and what you get after Blizzard's 5%. Right-click the
frame to empty it. It fills in the stack you picked (from the icons, your largest;
one of an item that doesn't stack); **Max** makes it all you have.
On the right is what's listed now, with sellers and the share of market value. The
button above it gets the listings again.

The suggested price is a copper under the cheapest auction that isn't yours (or
the same as yours, if yours is cheapest). Click a listing to go just under that
one, or **Market value** for your scan's. It asks first if a vendor pays more or
the price is under half the market value. A coin on an icon means a vendor pays
more than you'd get at the auction house.

Shift-click an item (or pick it and click **Block item**) to keep it out of
there, like gear you use, a fishing pole or food. Tick **Blocked items** to see
those again and unblock them. Each character has their own.

## Your auctions

**Sage Auctions** lists your auctions with time left. Sold ones are on top, marked
**Sold:**, with the money on its way and how long until it reaches your mailbox.
Above the list is what the sold ones brought in, and what the rest would (both after the 5% cut; hover for before). **Check prices** looks up
each item's cheapest auction that isn't yours and marks yours **Undercut** or
**Lowest**; before that, your scan marks what's **Maybe undercut**. **Cancel**
cancels the one you picked, after asking; shift-click one to cancel it without
being asked. **Cancel undercut** checks live prices first, then cancels one
undercut auction for each click, as the game wants.

The game only lets addons post, buy and cancel straight from a click, and can
still refuse. If it refuses a cancel, the button becomes **Blizzard's list**,
which uncovers Blizzard's own view so you can cancel in its Auctions tab.

## Looking up an item

`/asage lookup` or shift-clicking the minimap button opens a small window,
anywhere in the world. Type part of a name (or shift-click an item) to see its lowest
auction price, market value and how many were listed, from your last scan or shared
prices. `/asage copper ore` goes straight to that name. At the auction house, clicking a
result searches for it in Sage Buy. Only items that were for sale have a price. The first time, item names
take a moment to load; they're kept until the next patch.

## Settings

In the game's **Options > AddOns > Auction Sage**, or the cog beside **Scan prices**
in the auction house (`/asage settings` opens it too):

- **When the auction house opens, show**: the page you had open last time,
  Blizzard's Buy tab, Sage Buy, Sage Sell or Sage Auctions. Blizzard's own Sell and
  Auctions tabs can't be picked: switching Blizzard's tabs from an addon stops
  you using items from your bags.
- **Scan prices when the auction house opens**, but not if that auction house
  was scanned in the last 30 minutes (or however many you set; at least 15,
  Blizzard's limit).
- **Picking an item to resell selects auctions** up to so many percent over the
  cheapest, for Disenchant (5%) and Vendor profit (empty: all). Whatever you set, each one selected makes at
  least your **Least profit each**, going by the vendor price or the average
  value of the materials).
- **Keep my search after closing**: off, so Sage Buy starts fresh on Browse each
  time you open the auction house. On, your search, filters, results and open item
  are still there. Shopping lists, **Least profit** and **Chance** are always kept.
- **Right-clicking a bag item opens Sage Sell**: off, so at the auction house it
  opens Blizzard's Sell tab, unless you're already on Sage Sell. On, it always
  opens Sage Sell with that item.
- **Sell all you have, not one stack**: off. On, picking an item in Sage Sell fills
  in all of them, as **Max** does.
- **Show my bags in Sage Sell**: on. Off, that column is gone and what's listed gets
  the room. Right-click an item in your own bags to sell it, or drop it on the form.
- **Show market values**: on. Off, market values and shares of them are gone from
  Sage Buy, Sage Sell, the item lookup and tooltips, and the **Deals** filter does
  nothing. Disenchant still uses them to price materials, and you're still warned
  before paying far more, or asking far less, than the usual price.
- **Show on item tooltips**: vendor price, auction price (the lowest), market value,
  disenchant value, and amount listed with the age of the prices. Turn off any you
  don't want, and put them in any order with the arrows; an example tooltip beside them shows the result.
- **Minimap button**: on. Click it at the auction house for the Sage tabs; elsewhere
  it opens the Ledger if you have it, or the item lookup. Shift-click always opens the lookup. Right-click always opens
  the settings, and dragging moves it.
- **Share scans**, if you have Auction Sage Share.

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
- Gear with random suffixes is priced as one item.

## Commands

| Command | What it does |
|---|---|
| `/asage` | Opens or leaves the tabs at the auction house; elsewhere, the item lookup |
| `/asage lookup [name]` | Looks up what an item goes for |
| `/asage settings` | Opens the settings |
| `/asage scan` | Scans prices. With an item link, shows that item's price |
| `/asage scan check` | Compares the last scan with the auction house now |
| `/asage price` | Shows how old your prices are |
| `/asage price ruleset normal`, `pvp`, `rp`, `rppvp`, `hardcore` or `auto` | Fixes a wrong ruleset |

`/auctionsage` works too.

## Known limits

- Scans are saved when you log out or `/reload`, like all addon data.
- Blizzard allows one full scan every 15 minutes, for all addons together. A scan
  you leave or reload during still counts. Another addon's scan is read too.
- Auctionator's shopping lists can be bought from here but changed only in Auctionator.

## Building a release

`powershell -ExecutionPolicy Bypass -File .\build.ps1` writes `releases\AuctionSage-<version>.zip`. Tests: `pip install lupa`, then `python tools/test.py` (it also tests AuctionSage_Share, which isn't published yet, in a folder beside this one).
