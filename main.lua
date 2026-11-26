-- Set & Forget: the game clock follows your device, so Gen 2 and Gen 3 never
-- ask you to set it.
--
--   Gold / Silver / Crystal
--     * Oak's "What time is it?" screen (step `init_clock`) is removed, and the
--       new save is anchored to the device's time instead of the 10 AM default.
--     * Mom's "What day is it?" wheel and the Daylight Saving question that
--       follows it are skipped; the day comes from the device.
--   Ruby / Sapphire / Emerald
--     * The wall clock in your bedroom is set to the device time without
--       opening the clock screen.
--   FireRed / LeafGreen have no clock, so nothing changes there.
--
-- The clock modules are engine internals (manifest permission
-- `engine_internals`). Every touch is pcall-guarded: if a future engine moves
-- them, the mod logs a warning and the vanilla question runs as normal.

return function(mod)
  mod.options:define({
    { key = "sync_on_load", type = "toggle", label = "RESYNC OLD SAVES",
      default = false },
  })

  local function engine(name)
    local ok, m = pcall(require, name)
    if ok and type(m) == "table" then return m end
    mod.log:warn("set_and_forget: could not load %s; leaving the clock vanilla", name)
    return nil
  end

  local function deviceClock()
    local t = os.date("*t")
    return t.hour, t.min, (t.wday - 1) % 7, t.isdst and true or false
  end

  ---------------------------------------------------------------- Gen 2

  local function syncGen2(save)
    local Clock = engine("src.core.gen2.Clock")
    if not (Clock and type(save) == "table") then return false end
    local ok, err = pcall(function()
      local hour, minute, weekday, dst = deviceClock()
      Clock.setTime(save, hour, minute)
      Clock.setWeekday(save, weekday)
      save.rtc.dst = dst
      save.rtc.day = tonumber(os.date("%j")) or save.rtc.day
    end)
    if not ok then mod.log:warn("set_and_forget: gen2 sync failed: %s", tostring(err)) end
    return ok
  end

  -- Gen 2 resolves a `special` row's name through the running VM.
  local function gen2SpecialName(ctx, cmd)
    local vm = type(ctx) == "table" and ctx.vm or nil
    if not (vm and type(vm.specialName) == "function" and type(cmd) == "table") then
      return nil
    end
    local ok, name = pcall(vm.specialName, vm, cmd.id)
    return ok and name or nil
  end

  -- Mom's script (maps/PlayersHouse1F.asm) runs, inline after the wheel:
  --   writetext IsItDST / yesorno / iffalse .WrongDay /
  --   special InitialSetDSTFlag / yesorno / iffalse .SetDayOfWeek /
  --   sjump .DayOfWeekDone
  -- Returning the index of that sjump makes the VM run it next, which lands
  -- on .DayOfWeekDone with the whole DST ladder skipped. If the rows are not
  -- where we expect, return nil and only the wheel is skipped.
  local function gen2SkipDstLadder(ctx)
    local vm = ctx.vm
    local list, i = vm.cmdList, vm.cmdIndex
    if type(list) ~= "table" or type(i) ~= "number" then return nil end
    local sawDst = false
    for k = i + 1, math.min(#list, i + 12) do
      local row = list[k]
      if type(row) ~= "table" then return nil end
      if row.op == "special" then
        local name = gen2SpecialName(ctx, row)
        if name == "InitialSetDSTFlag" then sawDst = true
        else return nil end
      elseif row.op == "sjump" then
        return sawDst and k or nil
      end
    end
    return nil
  end

  if mod.generation == 2 then
    -- New Game: anchor before the engine's 10 AM default does.
    mod.hooks:wrap("save.new_game", function(next, save)
      save = next(save)
      syncGen2(save)
      return save
    end)

    -- Oak: drop the time-setting screen.
    mod.hooks:wrap("intro.oak_speech.build", function(next, steps, speech)
      steps = next(steps, speech)
      mod.ui.removeStep(steps, "init_clock")
      return steps
    end)

    -- Mom: answer the day wheel and the DST questions from the device.
    mod.hooks:wrap("script.command", function(next, ctx, name, args, cmd)
      if name == "special" and gen2SpecialName(ctx, cmd) == "SetDayOfWeek" then
        local game = mod.game
        if syncGen2((type(ctx) == "table" and ctx.save) or (game and game.save)) then
          return gen2SkipDstLadder(ctx)
        end
      end
      return next(ctx, name, args, cmd)
    end)
  end

  ---------------------------------------------------------------- Gen 3

  local function gen3Session(ctx)
    if type(ctx) == "table" and type(ctx.session) == "table" then return ctx.session end
    local Runtime = engine("src.core.game3.runtime")
    return Runtime and Runtime.getSession and Runtime.getSession() or nil
  end

  -- What StartWallClock does on confirm (pokeemerald/src/clock.c:76-82),
  -- with the device's time instead of the hands the player turned.
  local function setGen3Clock(sess, keepDays)
    local Rtc = engine("src.core.game3.rtc")
    if not (Rtc and type(sess) == "table") then return false end
    local ok, err = pcall(function()
      local info = Rtc.getInfo(sess)
      if keepDays then
        local days = Rtc.calcLocalTime(sess).days
        Rtc.calcLocalTimeOffset(sess, days, info.hour, info.minute, info.second)
      else
        Rtc.initLocalTimeOffset(sess, info.hour, info.minute)
        local TimeEvents = engine("src.core.game3.time_events")
        if TimeEvents then TimeEvents.init(sess) end
      end
    end)
    if not ok then mod.log:warn("set_and_forget: gen3 sync failed: %s", tostring(err)) end
    return ok
  end

  -- The script runs `fadescreen FADE_TO_BLACK` before StartWallClock, and the
  -- clock screen is what fades the field back in when it closes
  -- (natives_clock.lua / natives_rs.lua openClock). Skipping the screen means
  -- doing that fade ourselves, or the field stays black.
  local function fadeFieldBackIn()
    local Fade = engine("src.ui.game3.fade")
    if not (Fade and Fade.begin and Fade.MODE) then return end
    local ok, err = pcall(function()
      if Fade.clear then Fade.clear() end
      Fade.begin(Fade.MODE.FROM_BLACK, 1)
    end)
    if not ok then mod.log:warn("set_and_forget: fade-in failed: %s", tostring(err)) end
  end

  if mod.generation == 3 then
    mod.hooks:wrap("script.command", function(next, ctx, name, row)
      if name == "special" and type(row) == "table" then
        local Natives = engine("src.core.game3.scripting.natives")
        local okN, special = false, nil
        if Natives then okN, special = pcall(Natives.specialName, row.id or row[1]) end
        if okN and special == "StartWallClock" and setGen3Clock(gen3Session(ctx), false) then
          fadeFieldBackIn()
          return false -- handled, no yield: the script carries on
        end
      end
      return next(ctx, name, row)
    end)
  end

  ---------------------------------------------------------------- old saves

  -- Optional: snap an existing save's clock to the device on load. Gen 3 keeps
  -- its day count so daily events and berries are not reset.
  mod.events:on("save.loaded", function(ev)
    if not mod.options:get("sync_on_load") then return end
    if mod.generation == 2 then
      local save = ev and ev.save
      if type(save) == "table" and type(save.rtc) == "table" then syncGen2(save) end
    elseif mod.generation == 3 then
      local sess = gen3Session(nil)
      if type(sess) == "table" and sess.localTimeOffset then setGen3Clock(sess, true) end
    end
  end)
end
