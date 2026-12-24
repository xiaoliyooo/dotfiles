-- reload start
function reloadConfig(files)
	doReload = false
	for _, file in pairs(files) do
		if file:sub(-4) == ".lua" then
			doReload = true
		end
	end
	if doReload then
		hs.reload()
	end
end
myWatcher = hs.pathwatcher.new(os.getenv("HOME") .. "/.hammerspoon/", reloadConfig):start()
hs.alert.show("Config reloaded")
-- reload end

require("hs.ipc")

local timeAlert = require("modules.time_alert")
timeAlert.bindHotkeys()

local function bindMediaKey(key, mediaKey)
	hs.hotkey.bind({ "ctrl", "shift" }, key, function()
		hs.eventtap.event.newSystemKeyEvent(mediaKey, true):post()
		hs.eventtap.event.newSystemKeyEvent(mediaKey, false):post()
	end)
end

bindMediaKey("[", "PREVIOUS")
bindMediaKey("]", "NEXT")

local reminder = require("modules.reminder")
reminder.start()

local imSwitcher = require("modules.im_switcher")
imSwitcher.bindHotkeys()
imSwitcher.start()

neruBorder = require("modules.neru_border")
