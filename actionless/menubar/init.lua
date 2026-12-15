---------------------------------------------------------------------------
--- Menubar module, which aims to provide a freedesktop menu alternative
--
-- List of menubar keybindings:
-- ---
--
--  *  "Left"  | "C-j" select an item on the left
--  *  "Right" | "C-k" select an item on the right
--  *  "Backspace"     exit the current category if we are in any
--  *  "Escape"        exit the current directory or exit menubar
--  *  "Home"          select the first item
--  *  "End"           select the last
--  *  "Return"        execute the entry
--  *  "C-Return"      execute the command with awful.util.spawn
--  *  "C-M-Return"    execute the command in a terminal
--
-- @author Alexander Yakushev &lt;yakushev.alex@gmail.com&gt;
-- @copyright 2011-2012 Alexander Yakushev
-- @release v3.5.2-602-g4996334
-- @module menubar
---------------------------------------------------------------------------

-- Grab environment we need
local capi = {
    client = client,
    mouse = mouse,
    screen = screen
}
local awful = require("awful")
local common = require("awful.widget.common")
local theme = require("beautiful")
local wibox = require("wibox")
local gstring = require("gears.string")
local gfs = require("gears.filesystem")
local gmath = require("gears.math")


local function get_screen(s)
    return s and capi.screen[s]
end


-- menubar
local menubar_module = { mt = {} }
menubar_module.menu_gen = require("menubar.menu_gen")
menubar_module.utils = require("menubar.utils")
menubar_module.dmenugen = require("actionless.menubar.dmenugen")
menubar_module.clients = require("actionless.menubar.clients")


-- Options section

--- When true the .desktop files will be reparsed only when the
-- extension is initialized. Use this if menubar takes much time to
-- open.
menubar_module.cache_entries = true

--- When true the categories will be shown alongside application
-- entries.
menubar_module.show_categories = true

--- Specifies the geometry of the menubar. This is a table with the keys
-- x, y, width and height. Missing values are replaced via the screen's
-- geometry. However, missing height is replaced by the font size.
menubar_module.geometry = { width = nil,
                     height = nil,
                     x = nil,
                     y = nil }

--menubar_module.position = "bottom"
menubar_module.position = "top"

--- Width of blank space left in the right side.
menubar_module.right_margin = 50

--- Label used for "Next page", default "▶▶".
menubar_module.right_label = "▶▶"

--- Label used for "Previous page", default "◀◀".
menubar_module.left_label = "◀◀"

-- awful.widget.common.list_update adds three times a margin of dpi(4)
-- for each item:
-- @tfield number list_spacing
local list_spacing = theme.xresources.apply_dpi(4)

--- Allows user to specify custom parameters for prompt.run function
-- (like colors).
menubar_module.prompt_args = {}


--- Create new menubar instance
function menubar_module.create(...)
    local args = ... or {}
    local mm = menubar_module

    --local menubar = {mt = {}, menu_entries = {}}
    local menubar = {}
    menubar.instance = {}
    menubar.menu_entries = {}

    menubar.menu_gen = args.menu_gen or menubar_module.menu_gen
    menubar.cache_entries = args.cache_entries
    if menubar.cache_entries == nil then
        menubar.cache_entries = menubar_module.cache_entries
    end
    menubar.show_categories = args.show_categories
    if menubar.show_categories == nil then
        menubar.show_categories = menubar_module.show_categories
    end
    menubar.geometry = args.geometry or menubar_module.geometry
    menubar.prompt_args = args.prompt_args or menubar_module.prompt_args
    menubar.position = args.position or menubar_module.position
    menubar.right_margin = args.right_margin or menubar_module.right_margin
    menubar.right_label = args.right_label or menubar_module.right_label
    menubar.left_label = args.left_label or menubar_module.left_label

    menubar.term_prefix = args.term_prefix or menubar_module.utils.terminal .. " -e "

    menubar.history_path = args.history_path or (gfs.get_cache_dir() .. "/history_menu")


-- Private section
local current_item = 1
local previous_item = nil
local current_category = nil
local shownitems = nil

local common_args = { w = wibox.layout.fixed.horizontal(),
                      data = setmetatable({}, { __mode = 'kv' }) }

--- Wrap the text with the color span tag.
-- @param s The text.
-- @param c The desired text color.
-- @return the text wrapped in a span tag.
local function colortext(s, c)
    return "<span color='" .. awful.util.ensure_pango_color(c) .. "'>" .. s .. "</span>"
end

--- Get how the menu item should be displayed.
-- @param o The menu item.
-- @return item name, item background color, background image, item icon.
local function label(o, instance)
    local fg_color = theme.menubar_fg_normal or theme.menu_fg_normal or theme.fg_normal
    local bg_color = theme.menubar_bg_normal or theme.menu_bg_normal or theme.bg_normal
    if o.focused then
        fg_color = theme.menubar_fg_focus or theme.menu_fg_focus or theme.fg_focus
        bg_color = theme.menubar_bg_focus or theme.menu_bg_focus or theme.bg_focus
    end
    return colortext(gstring.xml_escape(o.name), fg_color),
           bg_color,
           nil,
           o.icon,
           o.icon and {icon_size=instance.geometry.height}
end

--- Perform an action for the given menu item.
-- @param o The menu item.
-- @return if the function processed the callback, new awful.prompt command, new awful.prompt prompt text.
local function perform_action(o, with_shell)
    if not o then return end
    if o.key then
        current_category = o.key
        local new_prompt = shownitems[current_item].name .. ": "
        previous_item = current_item
        current_item = 1
        return true, "", new_prompt
    elseif shownitems[current_item].cmdline then
        local is_string = type(shownitems[current_item].cmdline) == "string"
        -- @TODO: remove it:
        if menubar.menu_gen == menubar_module.dmenugen then
            menubar_module.dmenugen.add_history_record(shownitems[current_item].cmdline)
            menubar_module.dmenugen.history_save()
        end
        ----------
        local command = shownitems[current_item].cmdline
        if is_string then
            command = command:gsub("^TERM:", menubar.term_prefix)
            if with_shell then
                awful.spawn.with_shell(command)
            else
                awful.spawn.spawn(command)
            end
        else
            shownitems[current_item].cmdline()
        end
        -- Let awful.prompt execute dummy exec_callback and
        -- done_callback to stop the keygrabber properly.
        return false
    end
end

--- Cut item list to return only current page.
-- @tparam table all_items All items list.
-- @tparam str query Search query.
-- @return table List of items for current page.
function menubar:get_current_page(all_items, query, scr)
    scr = get_screen(scr)
    local instance = self:get_instance(scr)

    local compute_text_width = function(text, s)
        return wibox.widget.textbox.get_markup_geometry(text, s, instance.font)['width']
    end

    if not instance.prompt.width then
        instance.prompt.width = compute_text_width(instance.prompt.prompt, scr)
    end
    if not self.left_label_width then
        self.left_label_width = compute_text_width(self.left_label, scr)
    end
    if not self.right_label_width then
        self.right_label_width = compute_text_width(self.right_label, scr)
    end
    local border_width = theme.menubar_border_width or theme.menu_border_width or 0
    local available_space = instance.geometry.width - self.right_margin -
        self.right_label_width - self.left_label_width -
        compute_text_width(query..' ', scr) - instance.prompt.width

    local width_sum = 0
    local current_page = {}

    for i, item in ipairs(all_items) do
        item.width = item.width or (
            compute_text_width(label(item, instance), scr) +
            (item.icon and (instance.geometry.height + list_spacing) or 0) + list_spacing * 2
        )
        if width_sum + item.width > available_space then
            if current_item < i then
                table.insert(current_page, { name = self.right_label, icon = nil })
                break
            end
            current_page = { { name = self.left_label, icon = nil }, item, }
            width_sum = item.width
        else
            table.insert(current_page, item)
            width_sum = width_sum + item.width
        end
    end
    return current_page
end

--- Update the menubar according to the command entered by user.
-- @tparam str query Search query.
function menubar:menulist_update(scr)
    --query = query or ""
    local instance = self:get_instance(scr)
    if not instance.geometry then return end
    local query = instance.query or ""
    shownitems = {}
    local pattern = awful.util.query_to_pattern(query)
    local match_inside = {}

    -- First we add entries which names match the command from the
    -- beginning to the table shownitems, and the ones that contain
    -- command in the middle to the table match_inside.

    -- Add the categories
    if self.show_categories then
        for _, v in pairs(self.menu_gen.all_categories) do
            v.focused = false
            if not current_category and v.use then
                if string.match(v.name, pattern) then
                    if string.match(v.name, "^" .. pattern) then
                        table.insert(shownitems, v)
                    else
                        table.insert(match_inside, v)
                    end
                end
            end
        end
    end

    -- Add the applications according to their name and cmdline
    for i, v in ipairs(self.menu_entries) do
        v.focused = false
        local is_string = type(v.cmdline) == "string"
        if not current_category or v.category == current_category then
            if string.match(v.name, pattern) or (is_string and string.match(v.cmdline, pattern)) then
                if string.match(v.name, "^" .. pattern) or (is_string and string.match(v.cmdline, "^" .. pattern)) then
                    table.insert(shownitems, v)
                else
                    table.insert(match_inside, v)
                end
            end
        end
    end

    -- Now add items from match_inside to shownitems
    for i, v in ipairs(match_inside) do
        table.insert(shownitems, v)
    end

    --if #shownitems > 0 then
        -- Insert a run item value as the last choice
        table.insert(shownitems, { name = "Exec: " .. query, cmdline = query, icon = nil })

        if current_item > #shownitems then
            current_item = #shownitems
        end
        shownitems[current_item].focused = true
    --else
        --table.insert(shownitems, { name = "", cmdline = query, icon = nil })
    --end

    common.list_update(common_args.w, nil, function(o) return label(o, instance) end,
                       common_args.data,
                       self:get_current_page(shownitems, query, scr))
end

--- Refresh menubar's cache by reloading .desktop files.
function menubar:refresh(scr)
    self.menu_gen.generate(function(menu_entries)
        self.menu_entries = menu_entries
        local instance = self:get_instance(scr)
        if instance then
            self:menulist_update(scr)
        end
    end)
end

--- Awful.prompt keypressed callback to be used when the user presses a key.
-- @param mod Table of key combination modifiers (Control, Shift).
-- @param key The key that was pressed.
-- @param comm The current command in the prompt.
-- @return if the function processed the callback, new awful.prompt command, new awful.prompt prompt text.
local function prompt_keypressed_callback(mod, key, comm, scr)
    if key == "Left" or (mod.Control and key == "j") then
        current_item = math.max(current_item - 1, 1)
        return true
    elseif key == "Right" or (mod.Control and key == "k") then
        current_item = current_item + 1
        return true
    elseif key == "BackSpace" then
        if comm == "" and current_category then
            current_category = nil
            current_item = previous_item
            return true, nil, "Run: "
        end
    elseif key == "Escape" then
        if current_category then
            current_category = nil
            current_item = previous_item
            return true, nil, "Run: "
        end
    elseif key == "Home" then
        current_item = 1
        return true
    elseif key == "End" then
        current_item = #shownitems
        return true
    elseif key == "Delete" then
        -- @TODO:  allow extending hotkeys
        -- @TODO: remove it:
        if menubar.menu_gen == menubar_module.dmenugen then
            menubar_module.dmenugen.remove_history_record(
                shownitems[current_item].cmdline
            )
            menubar_module.dmenugen.history_save()
            menubar_module.dmenugen.history_check_load()
            menubar:refresh(scr)
            return true
        end
    elseif key == "space" and mod.Control then
        -- add to the cmdline
        nlog(current_item)
        local focused_item_number = current_item
        current_item = #shownitems
        return true, shownitems[focused_item_number].name
    elseif key == "Return" or key == "KP_Enter" then
        if mod.Mod1 then
            -- run command with terminal
            shownitems[current_item].cmdline = "TERM:"
                    .. shownitems[current_item].cmdline
        end
        return perform_action(shownitems[current_item], mod.Shift)
    end
    return false
end

function menubar:get_instance(scr)
    scr = get_screen(scr or awful.screen.focused() or 1)
    local scr_idx_str = tostring(scr.index)
    return self.instance[scr_idx_str]
end

--- Show the menubar on the given screen.
-- @param scr Screen number.
function menubar:show(scr)
    scr = get_screen(scr or awful.screen.focused() or 1)
    local fg_color = theme.menubar_fg_normal or theme.menu_fg_normal or theme.fg_normal
    local bg_color = theme.menubar_bg_normal or theme.menu_bg_normal or theme.bg_normal
    local border_width = theme.menubar_border_width or theme.menu_border_width or 0
    local border_color = theme.menubar_border_color or theme.menu_border_color
    local font = theme.menubar_font or theme.font or "Monospace 10"

    local scr_idx_str = tostring(scr.index)
    local instance = self:get_instance(scr)

    if not instance then
        -- Add to each category the name of its key in all_categories
        for k, v in pairs(self.menu_gen.all_categories) do
            v.key = k
        end

        if self.cache_entries then
            self:refresh(scr)
        end

        self.instance[scr_idx_str] = {
            wibox = wibox{
                ontop = true,
                bg = bg_color,
                fg = fg_color,
                border_width = border_width,
                border_color = border_color,
                font = font,
                screen = scr,
            },
            widget = common_args.w,
            prompt = awful.widget.prompt(),
            query = nil,
            count_table = nil,
            font = font,
        }
        instance = self.instance[scr_idx_str]
        local layout = wibox.layout.fixed.horizontal()
        layout:add(instance.prompt)
        layout:add(instance.widget)
        instance.wibox:set_widget(layout)
    end

    if instance.wibox and instance.wibox.visible then -- Menu already shown, exit
        return
    elseif not self.cache_entries then
        self:refresh(scr)
    end

    -- Set position and size
    local scrgeom = scr.workarea
    local geometry = self.geometry
    local y = geometry.y or scrgeom.y
    if self.position == 'bottom' then
        y = geometry.y or (
            scrgeom.y +
            scrgeom.height -
            border_width * 2 -
            (
                geometry.height or gmath.round(theme.get_font_height(font) * 1.5)
            )
        )
    end
    instance.geometry = {x = geometry.x or scrgeom.x,
                         y = y,
                         height = geometry.height or gmath.round(theme.get_font_height(font) * 1.5),
                         width = (geometry.width or scrgeom.width) - border_width * 2}
    instance.wibox:geometry(instance.geometry)

    current_item = 1
    current_category = nil
    self:menulist_update(scr)

    local default_prompt_args = {
        prompt              = "Run: ",
        textbox             = instance.prompt.widget,
        completion_callback = awful.completion.shell,
        history_path        = menubar.history_path,
        done_callback       = function() self:hide() end,
        changed_callback    = function(query)
            instance.query = query
            self:menulist_update(scr)
        end,
        keypressed_callback = function(mod, key, comm) return prompt_keypressed_callback(mod, key, comm, scr) end,
    }

    awful.prompt.run(setmetatable(menubar.prompt_args, {__index=default_prompt_args}))


    instance.wibox.visible = true
end

--- Hide the menubar.
function menubar:hide()
    local instance = self:get_instance(scr)
    instance.wibox.visible = false
end

--- Get a menubar wibox.
-- @return menubar wibox.
function menubar:get(scr)
    gdebug.deprecate("Use menubar.show() instead", { deprecated_in = 5 })
    scr = get_screen(scr or awful.screen.focused() or 1)
    menubar:refresh(scr)
    -- Add to each category the name of its key in all_categories
    for k, v in pairs(self.menu_gen.all_categories) do
        v.key = k
    end
    return common_args.w
end

menubar.__index = menubar

return menubar
end
------------------------------------------------------------------------------
-- menubar.create end
------------------------------------------------------------------------------


--- Compatibility layer with the previous API:
local fallback_menubar_instance
local function mb()
    if not fallback_menubar_instance then
        fallback_menubar_instance = menubar_module.create()
    end
    return fallback_menubar_instance
end
menubar_module.refresh = function(...) mb():refresh(...) end
menubar_module.show = function(...) mb():show(...) end
menubar_module.hide = function(...) mb():hide(...) end
menubar_module.get = function(...) mb():get(...) end
function menubar_module.mt:__call(...) return mb().get(...) end

return setmetatable(menubar_module, menubar_module.mt)

-- vim: filetype=lua:expandtab:shiftwidth=4:tabstop=8:softtabstop=4:textwidth=80
