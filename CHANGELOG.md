# Changelog

## 1.1.0 — 2026-12-31

### New

- **Item lookup**: type part of a name to see what an item goes for, anywhere, from your last scan. Shift-click the minimap button or type `/asage lookup`.
- **Bid** on an auction from its page in Sage Buy. Auctions without a buyout price are listed too, marked **bid only**.
- A minimap button, which you can turn off in the settings.
- Choose which lines show on item tooltips and in what order. The vendor price is there too, and the lowest price is now called **Auction**.
- Ctrl-click an item to see it in the dressing room.
- Many more settings, behind the cog beside Scan prices. They're also in the game's Options, under AddOns.

### Sage Buy

- Picking an item opens a page like Blizzard's, with quantity, unit price, total price, sellers and every price listed. Click a gear or bag listing to buy that one.
- The share of market value is colored, from light blue (cheap) through white (100%) to red (150% and up). Don't use market values? Turn them off in the settings.
- **Vendor profit** and **Disenchant** look up live prices by themselves. Picking an item selects only auctions within 5% of the cheapest (you can change that), and only ones that make your least profit.
- **Disenchant** shows the chance of a profit and finds only sure ones unless you lower **Chance**. It counts the 5% Blizzard takes when you sell the materials.
- Starts fresh each time you open the auction house. **Keep my search after closing** brings back the old way.

### Sage Sell

- A new page: your bags as icons, a form you read from top to bottom, and everything listed for the item, with sellers. Click a listing to go just under it.
- Drop an item on the form, or right-click it in your bags. Shift-click one in the list to block it.
- Fills in one stack, as Blizzard's page does. **Max** is all you have, and a setting makes that the usual.
- A button to refresh the listings, and settings to hide the bags or to have right-clicked bag items always open Sage Sell.

### Sage Auctions

- Sold auctions are on top, in green, with the money coming in and when you get it.

### Fixed

- **Scans** read every auction; they used to stop with less than half of them. They say so when the server refuses, and count the 15 minutes properly.
- Gear and bags listed several at one price: the price is for one, not for all of them.
- Items nobody is selling no longer look like a failed search.
- Sorting by name puts Page 2 before Page 12.
- Posting several of an item that doesn't stack no longer darkens part of the page.
- Looking an item up also updates its price in tooltips.
- Uses much less memory, and next to nothing away from the auction house.

## 1.0.0 — 2026-12-26

First version.

- **Scan prices** at the auction house, by hand or whenever you open it. Lowest price, market value and disenchant value show on item tooltips.
- **Sage Buy**: search with filters for category, rarity, level and price, and buy with the total shown first. Shopping lists with amounts, plus searches for items worth more at a vendor or disenchanted.
- **Sage Sell**: everything in your bags you can sell, with live prices and a warning when a vendor pays more. Block items you never want to sell.
- **Sage Auctions**: your auctions, which are undercut, and what the sold ones brought in. Cancel undercut auctions one click at a time.
