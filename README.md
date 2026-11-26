# Set & Forget

The game clock follows your device's clock, so Gen 2 and Gen 3 never ask you to set it.

## What it does

**Gold, Silver, Crystal**
- Oak's "What time is it?" screen is gone. A new save starts on your device's time instead of the 10 AM default.
- Mom's "What day is it?" wheel and the Daylight Saving questions after it are skipped. The day comes from your device.

**Ruby, Sapphire, Emerald**
- The wall clock in your bedroom sets itself to your device's time. The clock screen never opens.

**FireRed, LeafGreen** have no clock, so nothing changes there.

## Option

**RESYNC OLD SAVES** (off by default): when you load an existing save, snap its clock to your device. On Gen 3 the in-game day count is kept, so daily events and berries are not reset.

## Notes

- Needs the `engine_internals` permission, because the game clocks are not part of the modding API yet. If a future engine update moves them, the mod logs a warning and the normal clock question shows instead.
- Works on a new save (Gen 2) or before you've set the wall clock (Gen 3). Saves made without the mod keep their clock unless RESYNC OLD SAVES is on.
