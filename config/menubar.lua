local awful = require("awful")

local menubar = require("actionless.menubar")
--local awesome_menubar = require("menubar")

local menubars = {}


-- Menubar configuration
function menubars.init(context)

  -- @TODO: for some reason this is crashing
  --context.menu.menubar = awesome_menubar.get()
  --context.menu.menubar = menubar.create()

  local dmenugen = require("actionless.menubar.dmenugen")
  context.menu.dmenubar = menubar.create{
    term_prefix = context.cmds.tmux_run,
    position = 'bottom',
    history_path = awful.util.getdir("cache") .. "/history",
    cache_entries = false,
    menu_gen = dmenugen,
    default_action = dmenugen.action,
    extra_prompt_callback = dmenugen.extra_prompt_callback,
  }

  context.menu.clients_menubar = menubar.create{
    history_path = awful.util.getdir("cache") .. "/history_clients",
    cache_entries = false,
    menu_gen = require("actionless.menubar.clients"),
  }

end

return menubars
