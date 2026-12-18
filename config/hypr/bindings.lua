-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- Personal bindings ported from bindings.conf
o.bind("SUPER + B", "Browser", { omarchy = "browser" })
-- Replace SUPER+SHIFT+B (was: Browser) with Browser (private); SUPER+B opens normal Browser above.
o.rebind("SUPER + SHIFT + B", "Browser (private)", { omarchy = "browser --private" })
o.bind("SUPER + E", "Antigravity", { launch = "antigravity-ide" })
o.bind("ALT + F4", "System menu", { menu = "system" })
-- Replace SUPER+SHIFT+S (was: Google Maps) with Screenshot for Logitech MX Keys.
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
	o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
	o.bind_hold(
		"F9",
		"Start dictation (push-to-talk)",
		"omarchy-dictation start",
		"Stop dictation (push-to-talk)",
		"omarchy-dictation stop"
	)
end

-- >>> notes (added by omarchy-notes setup)
o.bind("SUPER + ALT + N", "Notes", "omarchy-shell shell toggle rafi.notes")
-- <<< notes
--
-- Toggle Global Window Tree overlay (e.g. Super + Shift + V)
o.bind(
	"SUPER + SHIFT + V",
	"Global Window Tree",
	"omarchy-shell -q shell toggle io.github.shrobin13.global-window-tree"
)
